<?php

declare(strict_types=1);

namespace App\Support;

/**
 * Anti VPN / proxy / IP-masking guard for attendance marking.
 *
 * Browser "change my IP" / VPN extensions tunnel HTTP traffic through a proxy.
 * We catch that with three independent, server-trustworthy signals:
 *
 *   1. Forwarding/proxy headers — anonymising proxies inject Via / Forwarded /
 *      X-Forwarded-For / Proxy-Connection etc. (skipped for our own trusted proxy).
 *   2. IP mismatch — the browser-detected public IP (via WebRTC STUN, which most
 *      extensions do NOT tunnel) differs from the IP the server actually sees.
 *   3. Office allow-list — the real connection IP is outside the configured
 *      office network (optional).
 *
 * The real connection IP is always REMOTE_ADDR — the one value a browser
 * extension cannot forge at the HTTP layer.
 */
final class NetworkGuard
{
    /** Headers whose presence indicates the request passed through a proxy. */
    private const PROXY_HEADERS = [
        'HTTP_VIA'              => 'Via',
        'HTTP_FORWARDED'        => 'Forwarded',
        'HTTP_X_FORWARDED_FOR'  => 'X-Forwarded-For',
        'HTTP_X_FORWARDED'      => 'X-Forwarded',
        'HTTP_FORWARDED_FOR'    => 'Forwarded-For',
        'HTTP_X_FORWARDED_HOST' => 'X-Forwarded-Host',
        'HTTP_CLIENT_IP'        => 'Client-IP',
        'HTTP_X_REAL_IP'        => 'X-Real-IP',
        'HTTP_PROXY_CONNECTION' => 'Proxy-Connection',
        'HTTP_X_PROXY_ID'       => 'X-Proxy-ID',
        'HTTP_X_PROXYUSER_IP'   => 'X-ProxyUser-Ip',
        'HTTP_CDN_LOOP'         => 'CDN-Loop',
    ];

    /** The true connection IP — cannot be forged by a browser extension. */
    public static function realIp(): string
    {
        $ip = $_SERVER['REMOTE_ADDR'] ?? '0.0.0.0';
        return self::sanitize($ip) ?? '0.0.0.0';
    }

    /**
     * Inspect the current request (+ optional browser-detected public IP) and
     * return a verdict array used both for the live preview and for enforcement.
     */
    public static function inspect(?string $clientIp = null): array
    {
        $real     = self::realIp();
        $clientIp = self::sanitize($clientIp);
        $reasons  = [];

        // 1) Forwarding / proxy headers present?
        $trustProxy = trim((string)Settings::get('trusted_proxies', '')) !== '';
        foreach (self::PROXY_HEADERS as $serverKey => $label) {
            if (empty($_SERVER[$serverKey])) {
                continue;
            }
            // If we sit behind our own reverse proxy, its XFF/forwarding is legit.
            if ($trustProxy && in_array($serverKey, [
                'HTTP_X_FORWARDED_FOR', 'HTTP_X_FORWARDED', 'HTTP_FORWARDED',
                'HTTP_FORWARDED_FOR', 'HTTP_X_FORWARDED_HOST', 'HTTP_X_REAL_IP',
            ], true)) {
                continue;
            }
            $reasons[] = 'proxy_header:' . $label;
        }

        // 2) Browser public IP differs from the server-seen IP → traffic is tunnelled.
        //    Only meaningful when both are real public addresses.
        if ($clientIp && self::isPublic($clientIp) && self::isPublic($real) && $clientIp !== $real) {
            $reasons[] = 'ip_mismatch';
        }

        // 3) Office IP allow-list (optional). Real IP must fall inside it.
        $allow = self::allowlist();
        if ($allow !== [] && !self::ipAllowed($real, $allow)) {
            $reasons[] = 'outside_network';
        }

        $reasons = array_values(array_unique($reasons));

        return [
            'real_ip'       => $real,
            'client_ip'     => $clientIp,
            'flagged'       => $reasons !== [],
            'reasons'       => $reasons,
            'message'       => self::explain($reasons),
            'enabled'       => (int)Settings::get('network_guard_enabled', '0') === 1,
            'has_allowlist' => $allow !== [],
        ];
    }

    /** Compact human reason string for the verdict. */
    private static function explain(array $reasons): string
    {
        if ($reasons === []) {
            return 'Network verified — no VPN/proxy detected.';
        }
        $parts = [];
        foreach ($reasons as $r) {
            if (str_starts_with($r, 'proxy_header:')) {
                $parts['proxy'] = 'a proxy/VPN was detected (forwarding headers)';
            } elseif ($r === 'ip_mismatch') {
                $parts['mismatch'] = 'your browser IP does not match your network IP (IP-masking extension)';
            } elseif ($r === 'outside_network') {
                $parts['outside'] = 'you are outside the allowed office network';
            }
        }
        return ucfirst(implode('; ', $parts)) . '.';
    }

    // ---- helpers -----------------------------------------------------------

    /** Parsed office allow-list (IPs or CIDRs) from settings; [] if not set. */
    private static function allowlist(): array
    {
        $raw = trim((string)Settings::get('ip_allowlist', ''));
        if ($raw === '') {
            return [];
        }
        $out = [];
        foreach (preg_split('/[\s,]+/', $raw) as $entry) {
            $entry = trim($entry);
            if ($entry !== '') {
                $out[] = $entry;
            }
        }
        return $out;
    }

    /** True if $ip matches any allow-list entry (exact IP or IPv4 CIDR). */
    private static function ipAllowed(string $ip, array $allow): bool
    {
        foreach ($allow as $entry) {
            if (str_contains($entry, '/')) {
                if (self::cidrMatch($ip, $entry)) {
                    return true;
                }
            } elseif (strcasecmp($ip, $entry) === 0) {
                return true;
            }
        }
        return false;
    }

    /** IPv4 CIDR match (e.g. 203.0.113.0/24). */
    private static function cidrMatch(string $ip, string $cidr): bool
    {
        [$subnet, $bits] = array_pad(explode('/', $cidr, 2), 2, '32');
        $ipLong     = ip2long($ip);
        $subnetLong = ip2long($subnet);
        if ($ipLong === false || $subnetLong === false) {
            return false; // non-IPv4 — CIDR not supported
        }
        $bits = (int)$bits;
        if ($bits < 0 || $bits > 32) {
            return false;
        }
        $mask = $bits === 0 ? 0 : (-1 << (32 - $bits));
        return ($ipLong & $mask) === ($subnetLong & $mask);
    }

    /** Validated IP string, or null. */
    private static function sanitize(?string $ip): ?string
    {
        if ($ip === null) {
            return null;
        }
        $ip = trim($ip);
        return filter_var($ip, FILTER_VALIDATE_IP) ? $ip : null;
    }

    /** True for a routable public IP (excludes private + reserved ranges). */
    private static function isPublic(string $ip): bool
    {
        return (bool)filter_var(
            $ip,
            FILTER_VALIDATE_IP,
            FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE
        );
    }
}
