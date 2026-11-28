<?php
/**
 * Minimal .env loader (no Composer dependency).
 * Parses KEY=VALUE lines into getenv()/$_ENV and exposes env() helper.
 */

if (!function_exists('load_env')) {
    function load_env(string $path): void
    {
        if (!is_file($path)) {
            return;
        }
        foreach (file($path, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
            $line = trim($line);
            if ($line === '' || str_starts_with($line, '#')) {
                continue;
            }
            [$key, $value] = array_pad(explode('=', $line, 2), 2, '');
            $key   = trim($key);
            $value = trim($value);
            // Strip surrounding quotes
            if (strlen($value) >= 2 &&
                (($value[0] === '"' && substr($value, -1) === '"') ||
                 ($value[0] === "'" && substr($value, -1) === "'"))) {
                $value = substr($value, 1, -1);
            }
            $_ENV[$key] = $value;
            putenv("$key=$value");
        }
    }
}

if (!function_exists('env')) {
    function env(string $key, mixed $default = null): mixed
    {
        $value = $_ENV[$key] ?? getenv($key);
        if ($value === false || $value === null || $value === '') {
            return $default;
        }
        return match (strtolower((string)$value)) {
            'true'  => true,
            'false' => false,
            'null'  => null,
            default => $value,
        };
    }
}

if (!function_exists('detect_app_env')) {
    /**
     * Decide whether this request/process runs in production or local dev.
     *  1. An APP_ENV set by the server itself (vhost SetEnv / real env var) wins.
     *  2. Web requests: localhost, 127.x, *.local/*.test and private LAN IPs are
     *     local; any other host (e.g. cloudgroups.in) is production.
     *  3. CLI (cron / migrations): Windows = the XAMPP dev box, else production.
     */
    function detect_app_env(): string
    {
        $forced = getenv('APP_ENV');
        if (is_string($forced) && $forced !== '') {
            return strtolower($forced) === 'production' ? 'production' : 'local';
        }
        if (PHP_SAPI === 'cli') {
            return PHP_OS_FAMILY === 'Windows' ? 'local' : 'production';
        }
        $host = strtolower(preg_replace('/:\d+$/', '', (string)($_SERVER['HTTP_HOST'] ?? $_SERVER['SERVER_NAME'] ?? '')));
        if ($host === '' || $host === 'localhost' || $host === '[::1]'
            || preg_match('/\.(local|test|localhost)$/', $host)) {
            return 'local';
        }
        if (filter_var($host, FILTER_VALIDATE_IP)
            && !filter_var($host, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE)) {
            return 'local';
        }
        return 'production';
    }
}

// .env holds the shared settings + local defaults; .env.production overrides
// the keys that differ on the live server. Deploy both files unchanged.
// Detect before loading: .env itself sets APP_ENV=local.
$__appEnv = detect_app_env();
load_env(dirname(__DIR__) . '/.env');
if ($__appEnv === 'production') {
    load_env(dirname(__DIR__) . '/.env.production');
}
