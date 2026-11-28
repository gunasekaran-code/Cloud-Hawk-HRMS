<?php
/**
 * Phase 30 migration — late check-in reason.
 *   attendance.late_reason: key_late | prior_permission | others
 *   attendance.late_note:   the employee's own text (for "others")
 * Idempotent. Run:  php database/phase30.php
 * (Attendance::ensureLateColumns() also adds them on first use.)
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

App\Models\Attendance::ensureLateColumns();
echo "  attendance.late_reason / late_note ready\n";
echo "Phase 30 done.\n";
