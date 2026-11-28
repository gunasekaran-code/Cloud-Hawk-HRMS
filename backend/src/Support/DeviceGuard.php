<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Request;
use App\Core\Response;

/**
 * Optional desktop-only lock. Off by default — phones, tablets and computers
 * can all use CloudHawk. Set DESKTOP_ONLY=true in backend/.env (and
 * VITE_DESKTOP_ONLY=true for the frontend build) to block phones again.
 *
 * When on: phones may not log in or use the API.
 * Detection is by User-Agent (phones identify as iPhone / Android … Mobile /
 * "Mobi"); tablets (iPad, Android tablets without "Mobile") are allowed.
 * The SPA additionally checks the physical screen size, which catches a phone
 * browser in "Request desktop site" mode.
 */
final class DeviceGuard
{
    private const PHONE_UA = '/iPhone|iPod|Windows Phone|IEMobile|BlackBerry|BB10|Opera Mini|webOS|Android.+Mobile|Mobile.+Firefox|\bMobi\b/i';

    public static function isPhone(string $userAgent): bool
    {
        return $userAgent !== '' && preg_match(self::PHONE_UA, $userAgent) === 1;
    }

    /** Stop the request with 403 when it comes from a phone. */
    public static function enforce(Request $request): void
    {
        if (env('DESKTOP_ONLY', false) === true && self::isPhone($request->userAgent())) {
            Response::error(
                'CloudHawk is available on desktop and laptop computers only. Please open it on a computer.',
                403,
                ['device' => ['desktop_only']]
            );
        }
    }
}
