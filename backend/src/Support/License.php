<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Database;

/**
 * Company licences (subscriptions).
 *
 * companies.plan + companies.license_expires_at hold the CURRENT licence;
 * the `licenses` table keeps every licence ever issued (key, period, users,
 * amount) as the history the Super Admin manages.
 *
 * A new self-registered company starts on a 7-day free trial. When the
 * current licence expires its users can still log in, but the app is locked
 * (402 license_expired) until the Super Admin renews it.
 */
final class License
{
    public const TRIAL_DAYS = 7;

    /** Built-in plans (fallback before phase33.php): plan => [label, days]. The live list is the `plans` table. */
    public const PLANS = [
        'trial'       => ['Free Trial', self::TRIAL_DAYS],
        'monthly'     => ['Monthly', 30],
        'quarterly'   => ['Quarterly', 90],
        'half_yearly' => ['Half-yearly', 180],
        'yearly'      => ['Yearly', 365],
        'lifetime'    => ['Lifetime', null],
    ];

    private static ?array $plans = null;

    /** Managed plans keyed by plan_key (incl. inactive ones — licences may still use them). */
    public static function plans(): array
    {
        if (self::$plans === null) {
            try {
                $rows = Database::fetchAll('SELECT * FROM plans ORDER BY sort_order, id');
            } catch (\Throwable $e) {
                $rows = [];
            }
            self::$plans = [];
            foreach ($rows as $r) {
                self::$plans[$r['plan_key']] = $r;
            }
            if (self::$plans === []) {
                foreach (self::PLANS as $k => [$label, $days]) {
                    self::$plans[$k] = ['plan_key' => $k, 'name' => $label, 'duration_days' => $days, 'price' => 0,
                                        'max_employees' => null, 'features' => '', 'is_active' => 1, 'highlight' => 0];
                }
            }
        }
        return self::$plans;
    }

    /** Forget cached plans (after the price list is edited). */
    public static function flushPlans(): void
    {
        self::$plans = null;
    }

    /** The company that runs the platform (CloudHawk) — OWNER_COMPANY_ID in .env, default 1. */
    public static function ownerCompanyId(): int
    {
        return (int)env('OWNER_COMPANY_ID', 1);
    }

    /** The owner company's Company Admin (sells & renews licences like the Super Admin). */
    public static function isOwnerAdmin(): bool
    {
        return Guard::isSuperAdmin() && Tenant::id() === self::ownerCompanyId();
    }

    /** The plan exists AND is switched on in Plans & pricing (issuable). */
    public static function isActive(string $plan): bool
    {
        return (int)(self::plans()[$plan]["is_active"] ?? 0) === 1;
    }

    public static function exists(string $plan): bool
    {
        return isset(self::plans()[$plan]);
    }

    public static function label(string $plan): string
    {
        return self::plans()[$plan]['name'] ?? ucfirst(str_replace('_', ' ', $plan));
    }

    /** Licence state of a company row (needs plan + license_expires_at). */
    public static function status(?array $company): ?array
    {
        if (!$company) {
            return null;
        }
        $plan = (string)($company['plan'] ?? 'lifetime');
        $exp  = $company['license_expires_at'] ?? null;
        $daysLeft = null;
        $expired = false;
        if ($exp) {
            $secs = strtotime((string)$exp) - time();
            $expired = $secs <= 0;
            $daysLeft = $expired ? 0 : (int)ceil($secs / 86400);
        }
        return [
            'plan'       => $plan,
            'plan_label' => self::label($plan),
            'is_trial'   => $plan === 'trial',
            'expires_at' => $exp,
            'days_left'  => $daysLeft,   // null = never expires
            'expired'    => $expired,
        ];
    }

    /** Licence state of the company with this id. */
    public static function forCompany(int $companyId): ?array
    {
        return self::status(Database::fetch(
            'SELECT plan, license_expires_at FROM companies WHERE id = ?', [$companyId]));
    }

    /** Human-friendly key, e.g. GAP-7F3A-91C2-0B8E-44D1. */
    public static function newKey(): string
    {
        return 'GAP-' . implode('-', str_split(strtoupper(bin2hex(random_bytes(8))), 4));
    }

    /**
     * Issue a licence: record it in history and make it the company's current
     * one. Renewing before expiry continues from the current end date, so no
     * paid days are lost. $customExpiry (Y-m-d) overrides the plan length.
     *
     * @return array the licences row
     */
    public static function issue(int $companyId, string $plan, ?int $maxEmployees = null, ?float $amount = null,
                                 ?string $note = null, ?int $createdBy = null, ?string $customExpiry = null): array
    {
        if (!self::exists($plan)) {
            throw new \InvalidArgumentException('Unknown plan: ' . $plan);
        }
        $company = Database::fetch('SELECT plan, license_expires_at FROM companies WHERE id = ?', [$companyId]);
        $now = time();
        // Paid renewals stack on an unexpired licence; a trial always starts now.
        $start = $now;
        if ($plan !== 'trial' && $company && $company['plan'] !== 'trial' && $company['license_expires_at']
            && strtotime((string)$company['license_expires_at']) > $now) {
            $start = strtotime((string)$company['license_expires_at']);
        }
        if ($customExpiry) {
            $expires = date('Y-m-d 23:59:59', strtotime($customExpiry));
            // Never let a custom date cut a licence short: it must end after it
            // starts (a renewal starts when the current paid licence ends).
            if (strtotime($expires) <= $start) {
                \App\Core\Response::error('Validation failed.', 422, ['expires_on' => [
                    'The end date must be after ' . date('d M Y', $start)
                    . ($start > $now ? ' (the current licence runs until then — leave the date empty to add the plan period).' : '.'),
                ]]);
            }
        } else {
            $days = self::plans()[$plan]['duration_days'];
            $expires = $days === null ? null : date('Y-m-d H:i:s', $start + (int)$days * 86400);
        }
        $startsAt = date('Y-m-d H:i:s', $start);
        $key = self::newKey();

        $id = Database::insert(
            'INSERT INTO licenses (company_id, plan, license_key, starts_at, expires_at, max_employees, amount, note, created_by)
             VALUES (?,?,?,?,?,?,?,?,?)',
            [$companyId, $plan, $key, $startsAt, $expires, $maxEmployees, $amount, $note, $createdBy]
        );
        Database::run(
            'UPDATE companies SET plan = ?, license_starts_at = ?, license_expires_at = ?, max_employees = ? WHERE id = ?',
            [$plan, $startsAt, $expires, $maxEmployees, $companyId]
        );
        // A licence answers the company's open plan request(s).
        try {
            foreach (Database::fetchAll("SELECT id, requested_by FROM plan_requests WHERE company_id = ? AND status = 'pending'", [$companyId]) as $req) {
                Database::run("UPDATE plan_requests SET status = 'approved', reviewed_by = ?, reviewed_at = NOW(), review_note = ? WHERE id = ?",
                    [$createdBy, 'Licence ' . $key . ' issued', $req['id']]);
                if ($req['requested_by']) {
                    \App\Models\Notification::create([
                        'user_id' => (int)$req['requested_by'], 'type' => 'plan_request',
                        'title' => 'Plan activated', 'message' => self::label($plan) . ' licence is now active. Licence key ' . $key . '.',
                    ]);
                }
            }
        } catch (\Throwable $e) {
            // plan_requests table missing (phase33 not run) — nothing to answer.
        }
        return Database::fetch('SELECT * FROM licenses WHERE id = ?', [$id]);
    }
}
