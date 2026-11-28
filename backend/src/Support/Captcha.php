<?php

declare(strict_types=1);

namespace App\Support;

use App\Core\Request;
use App\Core\Response;

/**
 * reCAPTCHA Enterprise check on login. Off until RECAPTCHA_API_KEY and
 * RECAPTCHA_PROJECT_ID are set in backend/.env.
 *
 * The Android app sends `captcha_token` with POST /auth/login. When a token
 * comes in it is assessed with Google (which is also what makes the key show
 * data in the Cloud console); an invalid token, a wrong action or a low score
 * is refused. Web / desktop / iOS have no token yet, so a missing token is let
 * through. If Google can't be reached, login is allowed and the error logged,
 * so an outage never locks everyone out.
 */
final class Captcha
{
    private const ENDPOINT = 'https://recaptchaenterprise.googleapis.com/v1/projects/%s/assessments?key=%s';

    public static function isEnabled(): bool
    {
        return (string)env('RECAPTCHA_API_KEY', '') !== '' && (string)env('RECAPTCHA_PROJECT_ID', '') !== '';
    }

    /** Stop the request with 403 when the login token fails the assessment. */
    public static function enforceLogin(Request $request): void
    {
        $token = trim((string)$request->input('captcha_token', ''));
        if (!self::isEnabled() || $token === '') {
            return;
        }

        $assessment = self::assess($token, (string)env('RECAPTCHA_SITE_KEY', ''));
        if ($assessment === null) {
            return; // Google unreachable — already logged.
        }

        $props  = $assessment['tokenProperties'] ?? [];
        $score  = (float)($assessment['riskAnalysis']['score'] ?? 0);
        $min    = (float)env('RECAPTCHA_MIN_SCORE', 0.5);
        $action = strtolower((string)($props['action'] ?? ''));

        if (empty($props['valid']) || $action !== 'login' || $score < $min) {
            error_log(sprintf(
                'reCAPTCHA refused login: valid=%s reason=%s action=%s score=%.2f',
                empty($props['valid']) ? 'no' : 'yes',
                (string)($props['invalidReason'] ?? '-'),
                $action ?: '-',
                $score
            ));
            Response::error(
                "We couldn't verify you're not a robot. Please try again.",
                403,
                ['captcha' => ['failed']]
            );
        }
    }

    /** Google's assessment, or null when the request itself failed. */
    private static function assess(string $token, string $siteKey): ?array
    {
        $url  = sprintf(self::ENDPOINT, rawurlencode((string)env('RECAPTCHA_PROJECT_ID')), rawurlencode((string)env('RECAPTCHA_API_KEY')));
        $body = json_encode(['event' => array_filter([
            'token'          => $token,
            'siteKey'        => $siteKey ?: null,
            'expectedAction' => 'login',
        ])]);

        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_POST           => true,
            CURLOPT_POSTFIELDS     => $body,
            CURLOPT_HTTPHEADER     => ['Content-Type: application/json'],
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT        => 8,
        ]);
        $raw    = curl_exec($ch);
        $status = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
        $error  = curl_error($ch);

        if ($raw === false || $status !== 200) {
            error_log("reCAPTCHA assessment failed ({$status}): " . ($error ?: (string)$raw));
            return null;
        }
        $data = json_decode((string)$raw, true);
        return is_array($data) ? $data : null;
    }
}
