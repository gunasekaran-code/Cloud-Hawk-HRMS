<?php
/**
 * CLI cron worker. Schedule via Windows Task Scheduler / cron, e.g. hourly:
 *   php console/cron.php
 *
 * Tasks:
 *  - Purge expired sessions (auto-logout).
 *  - Mark yesterday's no-shows as 'absent' (so reports are complete).
 *  - Send attendance reminders to employees who have not checked in today.
 */

declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

use App\Core\Auth;
use App\Core\Database;
use App\Models\Holiday;
use App\Models\Notification;
use App\Support\Tenant;

echo "[cron] " . date('c') . "\n";

/* 1. Purge expired sessions */
$purged = Auth::purgeExpired();
echo "  purged {$purged} expired sessions\n";

/* Everything else runs once per active company: each has its own holidays,
   Sundays-off, staff and settings. */
foreach (Database::fetchAll("SELECT id, name FROM companies WHERE status = 'active' ORDER BY id") as $company) {
Tenant::set((int)$company['id']);
echo "  -- company #{$company['id']} {$company['name']}\n";

/* 2. Mark yesterday's absentees (skip holidays and Sundays) */
$yesterday = date('Y-m-d', strtotime('-1 day'));
if (\App\Services\PayrollService::isWeekOff($yesterday)) {
    echo "  {$yesterday} is a holiday / Sunday — skipping absent marking\n";
    $absentees = [];
} else {
$absentees = Database::fetchAll(
    'SELECT u.id FROM users u
     WHERE u.role_id = 3 AND u.status = "active" AND ' . Tenant::col('u') . '
       AND NOT EXISTS (SELECT 1 FROM attendance a WHERE a.user_id = u.id AND a.attendance_date = ?)',
    [$yesterday]
);
foreach ($absentees as $u) {
    Database::run(
        'INSERT INTO attendance (user_id, attendance_date, status, remarks)
         VALUES (?,?,"absent","Auto-marked by system")
         ON DUPLICATE KEY UPDATE status = status',
        [$u['id'], $yesterday]
    );
}
echo "  marked " . count($absentees) . " absentees for {$yesterday}\n";
}

/* 3. Attendance reminders for today (run this in the morning) */
$today = date('Y-m-d');
// No reminders on a holiday / Sunday — nobody is expected to check in.
$pending = \App\Services\PayrollService::isWeekOff($today) ? [] : Database::fetchAll(
    'SELECT u.id FROM users u
     WHERE u.role_id = 3 AND u.status = "active" AND ' . Tenant::col('u') . '
       AND NOT EXISTS (SELECT 1 FROM attendance a WHERE a.user_id = u.id AND a.attendance_date = ?)',
    [$today]
);
foreach ($pending as $u) {
    Notification::push((int)$u['id'], 'attendance_reminder', 'Mark your attendance',
        'You have not checked in yet today. Please mark your attendance.');
}
echo "  sent " . count($pending) . " attendance reminders\n";

/* 4. Birthday & work-anniversary alerts (today only) */
$celebrations = \App\Controllers\CelebrationController::compute(1);
$sent = 0;
foreach ($celebrations['today']['birthdays'] as $b) {
    Notification::push((int)$b['user_id'], 'birthday', '🎂 Happy Birthday!',
        'Wishing you a wonderful birthday from the whole team!', true);
    $sent++;
}
foreach ($celebrations['today']['anniversaries'] as $a) {
    Notification::push((int)$a['user_id'], 'work_anniversary', '🎉 Happy Work Anniversary!',
        "Congratulations on {$a['years']} year(s) with us!", true);
    $sent++;
}
echo "  sent {$sent} celebration alerts\n";

/* 5. Licence reminders: 3 days / 1 day before the end, and when it ends (once a day) */
$lic = Database::fetch('SELECT plan, license_expires_at FROM companies WHERE id = ?', [$company['id']]);
if ($lic && $lic['license_expires_at'] && (int)$company['id'] !== \App\Support\License::ownerCompanyId()) {
    $secs = strtotime((string)$lic['license_expires_at']) - time();
    $days = $secs > 0 ? (int)ceil($secs / 86400) : 0;
    $endedRecently = $secs <= 0 && $secs > -2 * 86400;
    if (in_array($days, [3, 1], true) || $endedRecently) {
        $label = \App\Support\License::label((string)$lic['plan']);
        $ends  = date('d M Y, h:i A', strtotime((string)$lic['license_expires_at']));
        [$title, $msg] = $endedRecently
            ? ["Your {$label} has ended", "Your {$label} ended on {$ends}. Open Subscription → Plans to subscribe again — your data is safe."]
            : ["Your {$label} ends in {$days} day" . ($days === 1 ? '' : 's'), "Your {$label} ends on {$ends}. Renew from Subscription → Plans; the new period starts when this one ends."];
        $admins = Database::fetchAll("SELECT id, email FROM users WHERE company_id = ? AND role_id = 1 AND status = 'active'", [$company['id']]);
        $reminded = 0;
        foreach ($admins as $a) {
            $already = (int)Database::scalar(
                "SELECT COUNT(*) FROM notifications WHERE user_id = ? AND type = 'license_reminder' AND DATE(created_at) = CURDATE()", [$a['id']]);
            if ($already) continue;
            Notification::create(['user_id' => (int)$a['id'], 'type' => 'license_reminder', 'title' => $title, 'message' => $msg]);
            \App\Support\Mailer::send($a['email'], $title,
                "<div style='font-family:Arial,sans-serif'><h2 style='color:#4f46e5'>" . htmlspecialchars($title) . "</h2><p>"
                . htmlspecialchars($msg) . "</p><p style='color:#94a3b8;font-size:12px'>CloudHawk · GeoAttend Pro</p></div>");
            $reminded++;
        }
        echo "  licence reminder sent to {$reminded} admin(s)\n";
    }
}
}
echo "[cron] done\n";
