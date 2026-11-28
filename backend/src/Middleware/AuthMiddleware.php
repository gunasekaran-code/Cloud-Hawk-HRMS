<?php

declare(strict_types=1);

namespace App\Middleware;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;

/**
 * Rejects the request (401) unless a valid, non-expired session token is present.
 * Populates Auth::user() for downstream controllers.
 */
final class AuthMiddleware
{
    public function handle(Request $request): void
    {
        $user = Auth::authenticate($request);
        if (!$user) {
            Response::error('Unauthenticated or session expired. Please log in again.', 401);
        }
        // The platform Super Admin belongs to no company: it may only use the
        // platform console + its own account, never a company's data routes.
        if ($user['role_slug'] === 'platform_admin') {
            $p = $request->path;
            $allowed = str_starts_with($p, '/platform/') || in_array($p, [
                '/auth/me', '/auth/logout', '/auth/change-password', '/notifications', '/notifications/read',
            ], true);
            if (!$allowed) {
                Response::error('The Super Admin works from the Companies console. Use "Open as admin" to work inside a company.', 403);
            }
        } elseif ($user['company_id'] === null) {
            Response::error('Your account is not linked to a company. Contact the administrator.', 403);
        } elseif (empty($user['impersonated_by'])) {
            // Expired trial / licence: the account still signs in (to see why),
            // but the app is locked until the Super Admin renews the licence.
            $lic = \App\Support\License::status([
                'plan' => $user['company_plan'], 'license_expires_at' => $user['company_license_expires_at'],
            ]);
            $open = in_array($request->path, ['/auth/me', '/auth/logout', '/auth/change-password', '/license', '/license/request', '/payment-settings', '/notifications', '/notifications/read'], true);
            if ($lic && $lic['expired'] && !$open) {
                Response::error(
                    ($lic['is_trial'] ? 'Your 7-day free trial' : 'Your ' . $lic['plan_label'] . ' licence')
                    . ' ended on ' . date('d M Y', strtotime((string)$lic['expires_at'])) . '. Contact CloudHawk to activate a licence.',
                    402,
                    ['license' => ['expired']]
                );
            }
        }
        // Desktop/laptop only — phones are refused (logging out is still allowed).
        if ($request->path !== '/auth/logout') {
            \App\Support\DeviceGuard::enforce($request);
        }
        // Presence heartbeat: every authenticated request refreshes last_seen_at,
        // so "online" = seen within the last couple of minutes.
        // (A Super Admin support session does not make the company user look online.)
        if (!empty($user['impersonated_by'])) {
            return;
        }
        try { Database::run('UPDATE users SET last_seen_at = NOW() WHERE id = ?', [$user['id']]); }
        catch (\Throwable $e) { /* presence is best-effort */ }
    }
}
