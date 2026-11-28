<?php

declare(strict_types=1);

namespace App\Controllers;

use App\Core\Auth;
use App\Core\Request;
use App\Core\Response;
use App\Core\Validator;
use App\Models\Candidate;
use App\Models\JobOpening;
use App\Support\Activity;
use App\Support\Guard;

/**
 * Recruitment — job openings and the candidate pipeline.
 */
final class RecruitmentController
{
    private const STAGES = ['applied', 'screening', 'interview', 'offered', 'hired', 'rejected'];

    // ---- Job openings ------------------------------------------------------

    /** GET /jobs */
    public function jobs(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        Response::success(JobOpening::listAll($request->query['status'] ?? null));
    }

    /** POST /jobs */
    public function storeJob(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, ['title' => 'required|max:180']);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        $id = JobOpening::create([
            'title'           => trim((string)$request->input('title')),
            'department_id'   => $request->input('department_id') ?: null,
            'designation_id'  => $request->input('designation_id') ?: null,
            'employment_type' => $request->input('employment_type', 'full_time'),
            'location'        => $request->input('location') ?: null,
            'openings'        => (int)$request->input('openings', 1),
            'description'     => $request->input('description') ?: null,
            'status'          => $request->input('status', 'open'),
            'created_by'      => Auth::id(),
        ]);
        Activity::log(Auth::id(), 'job.create', 'job_openings', (string)$id, null, $request->ip());
        Response::success(JobOpening::find($id), 'Job opening created.', 201);
    }

    /** PUT /jobs/{id} */
    public function updateJob(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!JobOpening::find($id)) Response::error('Job not found.', 404);
        JobOpening::update($id, [
            'title'           => trim((string)$request->input('title')),
            'department_id'   => $request->input('department_id') ?: null,
            'designation_id'  => $request->input('designation_id') ?: null,
            'employment_type' => $request->input('employment_type', 'full_time'),
            'location'        => $request->input('location') ?: null,
            'openings'        => (int)$request->input('openings', 1),
            'description'     => $request->input('description') ?: null,
            'status'          => $request->input('status', 'open'),
        ]);
        Response::success(JobOpening::find($id), 'Job updated.');
    }

    /** DELETE /jobs/{id} */
    public function destroyJob(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!JobOpening::find($id)) Response::error('Job not found.', 404);
        JobOpening::delete($id);
        Response::success(null, 'Job opening deleted.');
    }

    // ---- Candidates --------------------------------------------------------

    /** GET /candidates?job_id=&stage= */
    public function candidates(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $jobId = isset($request->query['job_id']) ? (int)$request->query['job_id'] : null;
        $stage = $request->query['stage'] ?? null;
        Response::success([
            'candidates' => Candidate::listAll($jobId, $stage),
            'pipeline'   => Candidate::stageCounts(),
        ]);
    }

    /** POST /candidates */
    public function storeCandidate(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $v = new Validator($request->body, ['name' => 'required|max:150']);
        if ($v->fails()) Response::error('Validation failed.', 422, $v->errors());

        if ($request->input('job_opening_id') && !\App\Models\JobOpening::find((int)$request->input('job_opening_id'))) {
            Response::error('Job opening not found.', 404);
        }
        $id = Candidate::create([
            'job_opening_id' => $request->input('job_opening_id') ?: null,
            'name'           => trim((string)$request->input('name')),
            'email'          => $request->input('email') ?: null,
            'phone'          => $request->input('phone') ?: null,
            'source'         => $request->input('source') ?: null,
            'stage'          => $request->input('stage', 'applied'),
            'rating'         => $request->input('rating') !== null ? (int)$request->input('rating') : null,
            'interview_at'   => $request->input('interview_at') ?: null,
            'notes'          => $request->input('notes') ?: null,
        ]);
        Activity::log(Auth::id(), 'candidate.create', 'candidates', (string)$id, null, $request->ip());
        Response::success(Candidate::find($id), 'Candidate added.', 201);
    }

    /** PUT /candidates/{id} */
    public function updateCandidate(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Candidate::find($id)) Response::error('Candidate not found.', 404);
        if ($request->input('job_opening_id') && !\App\Models\JobOpening::find((int)$request->input('job_opening_id'))) {
            Response::error('Job opening not found.', 404);
        }
        Candidate::update($id, [
            'job_opening_id' => $request->input('job_opening_id') ?: null,
            'name'           => trim((string)$request->input('name')),
            'email'          => $request->input('email') ?: null,
            'phone'          => $request->input('phone') ?: null,
            'source'         => $request->input('source') ?: null,
            'rating'         => $request->input('rating') !== null ? (int)$request->input('rating') : null,
            'interview_at'   => $request->input('interview_at') ?: null,
            'notes'          => $request->input('notes') ?: null,
        ]);
        Response::success(Candidate::find($id), 'Candidate updated.');
    }

    /** PATCH /candidates/{id}/stage — move along the pipeline. */
    public function moveCandidate(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Candidate::find($id)) Response::error('Candidate not found.', 404);
        $stage = (string)$request->input('stage');
        if (!in_array($stage, self::STAGES, true)) {
            Response::error('Invalid stage.', 422, ['stage' => 'Unknown stage.']);
        }
        Candidate::update($id, ['stage' => $stage]);
        Activity::log(Auth::id(), 'candidate.stage', 'candidates', (string)$id, $stage, $request->ip());
        Response::success(Candidate::find($id), 'Candidate moved to ' . $stage . '.');
    }

    /** DELETE /candidates/{id} */
    public function destroyCandidate(Request $request): void
    {
        Guard::allow(['super_admin', 'admin']);
        $id = (int)$request->params['id'];
        if (!Candidate::find($id)) Response::error('Candidate not found.', 404);
        Candidate::delete($id);
        Response::success(null, 'Candidate removed.');
    }
}
