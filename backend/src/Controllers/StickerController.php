<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Models\Sticker;
use App\Support\Uploader;

/**
 * Chat stickers — a user creates/saves stickers from images, then sends them
 * by reference in the chat. Everything is scoped to the authenticated user.
 */
final class StickerController
{
    /** GET /stickers — the user's own stickers + global ones. */
    public function index(Request $request): void
    {
        Response::success(['stickers' => Sticker::forUser((int)Auth::id())]);
    }

    /** POST /stickers — save a new sticker from an uploaded image. */
    public function store(Request $request): void
    {
        $me = (int)Auth::id();
        if (empty($request->files['image']) || ($request->files['image']['error'] ?? 4) !== UPLOAD_ERR_OK) {
            Response::error('Please choose an image for the sticker.', 422, ['image' => ['Image is required.']]);
        }
        // Cap how many private stickers a user can keep.
        $count = (int)\App\Core\Database::scalar('SELECT COUNT(*) FROM stickers WHERE user_id = ?', [$me]);
        if ($count >= 60) {
            Response::error('Sticker limit reached (60). Delete some first.', 422);
        }

        $url = Uploader::fromUpload($request->files['image'], 'stickers', 'stk_' . $me);
        $name = trim((string)$request->input('name'));
        if (mb_strlen($name) > 80) { $name = mb_substr($name, 0, 80); }

        $id = Sticker::create([
            'user_id'    => $me,
            'name'       => $name !== '' ? $name : null,
            'image_path' => $url,
            'is_global'  => 0,
        ]);
        Response::success(['sticker' => Sticker::find($id)], 'Sticker saved.', 201);
    }

    /** DELETE /stickers/{id} — remove the user's own sticker. */
    public function destroy(Request $request): void
    {
        $me = (int)Auth::id();
        $id = (int)$request->params['id'];
        $s = Sticker::find($id);
        if (!$s) { Response::error('Sticker not found.', 404); }
        if ((int)$s['is_global'] === 1 || (int)$s['user_id'] !== $me) {
            Response::error('You can only delete your own stickers.', 403);
        }
        Sticker::delete($id);
        Response::success([], 'Sticker deleted.');
    }
}
