<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Asset;
use App\Models\AssetAssignment;
use App\Support\Activity;
use App\Support\Guard;
use App\Models\Notification;

/**
 * Asset management — company equipment (laptops, phones, SIMs, …),
 * assignment to employees and return tracking.
 */
final class AssetController
{
    /** GET /assets?status= — all assets with current holder (admin). */
    public function index(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        Response::success(Asset::listAll($request->query['status'] ?? null));
    }

    /** GET /assets/mine — the caller's currently held assets (employee self-service). */
    public function mine(Request $request): void
    {
        Response::success(Asset::forUser(Auth::id()));
    }

    /** GET /assets/{id}/history — assignment history for an asset (admin). */
    public function history(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Asset::find($id)) Response::error('Asset not found.', 404);
        Response::success(Asset::history($id));
    }

    /** POST /assets — register a new asset (admin). */
    public function store(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, [
            'asset_tag' => 'required|max:60',
            'name'      => 'required|max:150',
        ]);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $id = Asset::create([
            'asset_tag' => trim((string)$request->input('asset_tag')),
            'name'      => trim((string)$request->input('name')),
            'category'  => $request->input('category') ?: null,
            'serial_no' => $request->input('serial_no') ?: null,
            'status'    => $request->input('status', 'available'),
            'notes'     => $request->input('notes') ?: null,
        ]);
        Activity::log(Auth::id(), 'asset.create', 'assets', (string)$id, null, $request->ip());
        Response::success(Asset::find($id), 'Asset registered.', 201);
    }

    /** PUT /assets/{id} — edit asset details (admin). */
    public function update(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Asset::find($id)) Response::error('Asset not found.', 404);
        Asset::update($id, [
            'asset_tag' => trim((string)$request->input('asset_tag')),
            'name'      => trim((string)$request->input('name')),
            'category'  => $request->input('category') ?: null,
            'serial_no' => $request->input('serial_no') ?: null,
            'notes'     => $request->input('notes') ?: null,
        ]);
        Response::success(Asset::find($id), 'Asset updated.');
    }

    /** DELETE /assets/{id} — admin. */
    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Asset::find($id)) Response::error('Asset not found.', 404);
        Asset::delete($id);
        Response::success(null, 'Asset deleted.');
    }

    /** POST /assets/{id}/assign — issue an asset to an employee (admin). */
    public function assign(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        $asset = Asset::find($id);
        if (!$asset) Response::error('Asset not found.', 404);
        if ($asset['status'] === 'assigned') Response::error('Asset is already assigned. Return it first.', 409);

        $v = new Validator($request->body, ['user_id' => 'required|integer']);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $userId = (int)$request->input('user_id');
        \App\Support\Tenant::assertUser($userId);
        AssetAssignment::create([
            'asset_id'         => $id,
            'user_id'          => $userId,
            'assigned_at'      => date('Y-m-d H:i:s'),
            'assign_condition' => $request->input('assign_condition') ?: null,
            'notes'            => $request->input('notes') ?: null,
        ]);
        Asset::update($id, ['status' => 'assigned']);
        Activity::log(Auth::id(), 'asset.assign', 'assets', (string)$id, 'user ' . $userId, $request->ip());
        Notification::push($userId, 'asset', 'Asset assigned',
            'You have been issued: ' . $asset['name'] . ' (' . $asset['asset_tag'] . ').');
        Response::success(Asset::find($id), 'Asset assigned.');
    }

    /** POST /assets/{id}/return — mark the open assignment returned (admin). */
    public function returnAsset(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        $asset = Asset::find($id);
        if (!$asset) Response::error('Asset not found.', 404);

        $open = AssetAssignment::openForAsset($id);
        if (!$open) Response::error('This asset is not currently assigned.', 409);

        AssetAssignment::update((int)$open['id'], [
            'returned_at' => date('Y-m-d H:i:s'),
            'notes'       => $request->input('notes') ?: $open['notes'],
        ]);
        Asset::update($id, ['status' => $request->input('status', 'available')]);
        Activity::log(Auth::id(), 'asset.return', 'assets', (string)$id, null, $request->ip());
        Response::success(Asset::find($id), 'Asset returned.');
    }
}
