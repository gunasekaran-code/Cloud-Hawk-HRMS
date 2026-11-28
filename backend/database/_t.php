<?php require __DIR__.'/../config/bootstrap.php'; use App\Core\Database;
echo Database::scalar("SELECT qr_token FROM users WHERE role_id=3 LIMIT 1");
