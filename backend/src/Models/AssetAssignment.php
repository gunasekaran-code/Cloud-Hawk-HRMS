<?php

declare(strict_types=1);

namespace App\Models;

use App\Core\Database;

final class AssetAssignment extends BaseModel
{
    protected static string $table = 'asset_assignments';
    protected static array $fillable = [
        'asset_id', 'user_id', 'assigned_at', 'returned_at', 'assign_condition', 'notes',
    ];
    protected static ?string $ownerColumn = 'user_id';

    /** The open (not-yet-returned) assignment for an asset, if any. */
    public static function openForAsset(int $assetId): ?array
    {
        return Database::fetch(
            'SELECT * FROM asset_assignments WHERE asset_id = ? AND returned_at IS NULL ORDER BY id DESC LIMIT 1',
            [$assetId]
        );
    }
}
