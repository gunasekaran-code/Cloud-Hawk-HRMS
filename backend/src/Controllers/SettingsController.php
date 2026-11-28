<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Database;
use App\Core\Request;
use App\Core\Response;
use App\Support\Activity;
use App\Support\Guard;
use App\Support\Settings;
use App\Support\Tenant;

final class SettingsController
{
    /** GET /lookups — reference data for forms (roles, departments, designations, leave types). */
    public function lookups(Request $request): void
    {
        // /health is public (no company): answer with the static role list only.
        if (Tenant::id() === null) {
            Response::success(['roles' => Database::fetchAll('SELECT id, name, slug FROM roles WHERE id <> 4 ORDER BY id')]);
        }
        $c = Tenant::col();
        Response::success([
            // The platform role is never offered inside a company.
            'roles'        => Database::fetchAll('SELECT id, name, slug FROM roles WHERE id <> 4 ORDER BY id'),
            'departments'  => Database::fetchAll("SELECT id, name FROM departments WHERE status='active' AND {$c} ORDER BY name"),
            'designations' => Database::fetchAll("SELECT id, name, department_id FROM designations WHERE status='active' AND {$c} ORDER BY name"),
            'leave_types'  => Database::fetchAll("SELECT id, name FROM leave_types WHERE status='active' AND {$c} ORDER BY name"),
            'shifts'       => Database::fetchAll("SELECT id, name, start_time, end_time FROM shifts WHERE status='active' AND {$c} ORDER BY start_time"),
            'managers'     => Database::fetchAll("SELECT id, full_name, employee_code FROM users WHERE status='active' AND {$c} ORDER BY full_name"),
            'company'      => Tenant::company(),
        ]);
    }

    /** GET /settings */
    public function index(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        // company_name always mirrors the company record.
        Response::success(['company_name' => Tenant::company()['name'] ?? ''] + Settings::all());
    }

    /** PUT /settings */
    public function update(Request $request): void
    {
        Guard::allow(['super_admin']);
        foreach ($request->body as $key => $value) {
            if ($key === '_csrf') continue;
            if ($key === 'company_name') {
                // The company's name lives on its record (the Super Admin sees it too).
                $name = trim((string)$value);
                if ($name !== '') {
                    Database::run('UPDATE companies SET name = ? WHERE id = ?', [mb_substr($name, 0, 150), Tenant::require()]);
                }
                continue;
            }
            Settings::set((string)$key, (string)$value);
        }
        Activity::log(Auth::id(), 'settings.update', 'settings', null, null, $request->ip());
        Response::success(['company_name' => Tenant::company()['name'] ?? ''] + Settings::all(), 'Settings updated.');
    }

    /** GET /geofences — readable by any logged-in user (office locations for attendance). */
    public function geofences(Request $request): void
    {
        Response::success(Database::fetchAll('SELECT * FROM geofences WHERE ' . Tenant::col() . ' ORDER BY id DESC'));
    }

    /** POST /geofences */
    public function storeGeofence(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = Database::insert(
            'INSERT INTO geofences (company_id, name, latitude, longitude, radius_m, status) VALUES (?,?,?,?,?,?)',
            [
                Tenant::require(),
                $request->input('name', 'Site'),
                (float)$request->input('latitude'),
                (float)$request->input('longitude'),
                (int)$request->input('radius_m', 200),
                $request->input('status', 'active'),
            ]
        );
        Activity::log(Auth::id(), 'geofence.create', 'geofences', (string)$id, null, $request->ip());
        Response::success(['id' => $id], 'Geofence created.', 201);
    }

    /** DELETE /geofences/{id} */
    public function destroyGeofence(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        Database::run('DELETE FROM geofences WHERE id = ? AND ' . Tenant::col(), [(int)$request->params['id']]);
        Response::success(null, 'Geofence deleted.');
    }
}
