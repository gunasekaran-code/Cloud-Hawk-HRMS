<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Department;
use App\Support\Activity;
use App\Support\Approval;
use App\Support\Guard;

final class DepartmentController
{
    public function index(Request $request): void
    {
        Response::success(Department::withCounts());
    }

    public function store(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, ['name' => 'required|max:120']);
        if ($v->fails()) {
            Response::error('Validation failed.', 422, $v->errors());
        }
        $data = [
            'name'        => trim((string)$request->input('name')),
            'description' => $request->input('description'),
            'status'      => $request->input('status', 'active'),
        ];
        Approval::intercept('department', 'create', null, $data, "Create department '{$data['name']}'");
        $id = Department::create($data);
        Activity::log(Auth::id(), 'department.create', 'departments', (string)$id, null, $request->ip());
        Response::success(Department::find($id), 'Department created.', 201);
    }

    public function update(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Department::find($id)) {
            Response::error('Department not found.', 404);
        }
        $data = $request->only(['name', 'description', 'status']);
        Approval::intercept('department', 'update', $id, $data, "Update department #{$id}");
        Department::update($id, $data);
        Activity::log(Auth::id(), 'department.update', 'departments', (string)$id, null, $request->ip());
        Response::success(Department::find($id), 'Department updated.');
    }

    public function destroy(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Department::find($id)) {
            Response::error('Department not found.', 404);
        }
        Approval::intercept('department', 'delete', $id, [], "Delete department #{$id}");
        Department::delete($id);
        Activity::log(Auth::id(), 'department.delete', 'departments', (string)$id, null, $request->ip());
        Response::success(null, 'Department deleted.');
    }
}
