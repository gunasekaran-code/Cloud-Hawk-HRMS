<?php
/**
 * Web migration runner for hosting without SSH (cPanel).
 *
 *   https://cloudgroups.in/backend/public/run-migrations.php?key=<MIGRATE_KEY>
 *   optional: &from=30&to=36            phase range (default 30–36)
 *             &email=you@x.com&password=Secret@123   Super Admin login for phase 31
 *
 * Protected by MIGRATE_KEY in .env.production — without a matching key it
 * refuses to run. Every phase is idempotent, so running it twice is safe.
 */
declare(strict_types=1);

require dirname(__DIR__) . '/config/bootstrap.php';

header('Content-Type: text/plain; charset=utf-8');
header('Cache-Control: no-store');

$key = (string)env('MIGRATE_KEY', '');
if ($key === '' || !hash_equals($key, (string)($_GET['key'] ?? ''))) {
    http_response_code(403);
    exit("Forbidden. Set MIGRATE_KEY in backend/.env.production and open this page with ?key=<that value>.\n");
}

ini_set('display_errors', '1');
error_reporting(E_ALL);
set_time_limit(300);

$from = max(2, (int)($_GET['from'] ?? 30));
$to   = min(99, (int)($_GET['to'] ?? 37));
// phase31.php reads the Super Admin login from $argv[1] / $argv[2].
$phaseArgv = ['run-migrations', (string)($_GET['email'] ?? 'platform@geoattend.test'), (string)($_GET['password'] ?? '')];

/** Run one phase in its own scope (each file defines its own helpers). */
function run_phase(string $file, array $argv): void
{
    include $file;
}

echo "Running migrations phase {$from} → {$to}\n\n";
for ($n = $from; $n <= $to; $n++) {
    $file = dirname(__DIR__) . "/database/phase{$n}.php";
    if (!is_file($file)) {
        continue;
    }
    echo "--- phase{$n} ---\n";
    try {
        run_phase($file, $phaseArgv);
    } catch (\Throwable $e) {
        echo "ERROR in phase{$n}: " . $e->getMessage() . "\n";
        echo "Stopped — fix the error above and run again (finished phases are skipped automatically).\n";
        exit;
    }
    echo "\n";
}
echo "All done. Delete MIGRATE_KEY from .env.production (or change it) when you are finished.\n";
