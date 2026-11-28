<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

/**
 * Reusable chat stickers. A sticker is either private (owned by user_id) or
 * global (is_global = 1, usable by everyone). Sent by reference via
 * messages.sticker_id, so the image is uploaded once and reused.
 */
final class Sticker extends BaseModel
{
    protected static string $table = 'stickers';
    protected static array $fillable = ['user_id', 'name', 'image_path', 'is_global'];
    protected static ?string $ownerColumn = 'user_id';

    /** Stickers a user may see/use: their own + all global ones (newest first). */
    public static function forUser(int $userId): array
    {
        return Database::fetchAll(
            "SELECT id, user_id, name, image_path, is_global, created_at
             FROM stickers
             WHERE " . \App\Support\Tenant::owns('user_id') . " AND (is_global = 1 OR user_id = ?)
             ORDER BY is_global DESC, id DESC",
            [$userId]
        );
    }

    /** True if the user is allowed to send this sticker. */
    public static function usableBy(int $stickerId, int $userId): ?array
    {
        return Database::fetch(
            'SELECT id, image_path, name FROM stickers WHERE id = ? AND (is_global = 1 OR user_id = ?) AND '
                . \App\Support\Tenant::owns('user_id'),
            [$stickerId, $userId]
        );
    }
}
