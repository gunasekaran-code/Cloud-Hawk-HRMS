<?php
/**
 * GeoAttend Pro — API front controller.
 * All requests are routed through here (see public/.htaccess).
 */

declare(strict_types=1);

use App\Core\Request;
use App\Core\Response;
use App\Core\Router;
use App\Middleware\AuthMiddleware;
use App\Middleware\CsrfMiddleware;
use App\Controllers\AuthController;
use App\Controllers\EmployeeController;
use App\Controllers\DepartmentController;
use App\Controllers\DesignationController;
use App\Controllers\AttendanceController;
use App\Controllers\LeaveController;
use App\Controllers\MonthlyTargetController;
use App\Controllers\DashboardController;
use App\Controllers\ReportController;
use App\Controllers\NotificationController;
use App\Controllers\ProfileController;
use App\Controllers\SecurityController;
use App\Controllers\SettingsController;
use App\Controllers\HolidayController;
use App\Controllers\ShiftController;
use App\Controllers\RegularizationController;
use App\Controllers\DocumentController;
use App\Controllers\PayrollController;
use App\Controllers\CelebrationController;
use App\Controllers\ClientController;
use App\Controllers\PurchaseController;
use App\Controllers\AnnouncementController;
use App\Controllers\ExpenseController;
use App\Controllers\TaskController;
use App\Controllers\TicketController;
use App\Controllers\MeetingController;
use App\Controllers\WorkPlanController;
use App\Controllers\RecruitmentController;
use App\Controllers\OnboardingController;
use App\Controllers\AppraisalController;
use App\Controllers\HrLetterController;
use App\Controllers\AssetController;
use App\Controllers\ChangeRequestController;
use App\Controllers\ApprovalCenterController;
use App\Controllers\LateApprovalController;
use App\Controllers\MessageController;
use App\Controllers\StickerController;
use App\Controllers\PermissionController;
use App\Controllers\PlatformController;
use App\Controllers\PlanController;

require dirname(__DIR__) . '/config/bootstrap.php';

/* ---- CORS (SPA on a different origin / port) ---- */
// Production: only FRONTEND_URL (the SPA is normally same-origin anyway).
// Local dev: also any localhost / 127.x / LAN-IP origin on any port, so the
// Vite dev server works whatever port or device it is opened from.
$origin   = $_SERVER['HTTP_ORIGIN'] ?? '';
$frontend = rtrim((string)env('FRONTEND_URL', ''), '/');
$isLocal  = env('APP_ENV', 'production') !== 'production';
$allowOrigin = $origin !== '' && (
    $origin === $frontend
    || ($isLocal && preg_match('#^https?://(localhost|127\.\d+\.\d+\.\d+|10\.[\d.]+|192\.168\.[\d.]+|172\.(1[6-9]|2\d|3[01])\.[\d.]+)(:\d+)?$#', $origin))
);
if ($allowOrigin) {
    header('Access-Control-Allow-Origin: ' . $origin);
}
header('Vary: Origin');
header('Access-Control-Allow-Credentials: true');
header('Access-Control-Allow-Headers: Content-Type, Authorization, X-CSRF-Token, X-Session-Token');
header('Access-Control-Allow-Methods: GET, POST, PUT, PATCH, DELETE, OPTIONS');

if (($_SERVER['REQUEST_METHOD'] ?? '') === 'OPTIONS') {
    http_response_code(204);
    exit;
}

/* ---- Global exception handler -> JSON ---- */
set_exception_handler(function (\Throwable $e): void {
    $debug = (bool)env('APP_DEBUG', false);
    error_log($e->getMessage() . "\n" . $e->getTraceAsString());
    Response::error(
        $debug ? $e->getMessage() : 'Internal server error.',
        500,
        $debug ? ['trace' => explode("\n", $e->getTraceAsString())] : []
    );
});

$router  = new Router();
$auth    = [AuthMiddleware::class];                       // authenticated
$secured = [AuthMiddleware::class, CsrfMiddleware::class]; // authenticated + CSRF

/* ============================ ROUTES ============================ */

// Health check
$router->get('/health', [SettingsController::class, 'lookups']); // light ping (returns lookups)

// ---- Auth (public) ----
$router->post('/auth/login',           [AuthController::class, 'login']);
$router->post('/auth/register',        [AuthController::class, 'register']); // self sign-up, 7-day free trial
$router->post('/auth/forgot-password', [AuthController::class, 'forgotPassword']);
$router->post('/auth/verify-otp',      [AuthController::class, 'verifyOtp']);
$router->post('/auth/reset-password',  [AuthController::class, 'resetPassword']);

// ---- Public employee ID card (QR scan target) ----
$router->get('/employee-card/{token}', [EmployeeController::class, 'card']);
// ---- Auth (protected) ----
$router->get ('/auth/me',              [AuthController::class, 'me'],             $auth);
$router->post('/auth/logout',          [AuthController::class, 'logout'],         $secured);
$router->post('/auth/change-password', [AuthController::class, 'changePassword'], $secured);

// ---- Platform Super Admin: companies (multi-company SaaS console) ----
$router->get  ('/platform/overview',                   [PlatformController::class, 'overview'],      $auth);
$router->get  ('/platform/companies',                  [PlatformController::class, 'index'],         $auth);
$router->post ('/platform/companies',                  [PlatformController::class, 'store'],         $secured);
$router->get  ('/platform/companies/{id}',             [PlatformController::class, 'show'],          $auth);
$router->put  ('/platform/companies/{id}',             [PlatformController::class, 'update'],        $secured);
$router->post ('/platform/companies/{id}/admins',      [PlatformController::class, 'addAdmin'],      $secured);
$router->post ('/platform/companies/{id}/impersonate', [PlatformController::class, 'impersonate'],   $secured);
$router->post ('/platform/users/{id}/reset-password',  [PlatformController::class, 'resetPassword'], $secured);
$router->patch('/platform/users/{id}/status',          [PlatformController::class, 'setUserStatus'], $secured);

$router->get  ('/platform/licenses',                   [PlatformController::class, 'licenses'],      $auth);
$router->post ('/platform/companies/{id}/license',     [PlatformController::class, 'issueLicense'],  $secured);

// ---- Company licence (Company Admin / HR) ----
$router->get('/license', [AuthController::class, 'license'], $auth);
$router->post('/license/subscribers/{id}', [AuthController::class, 'renewSubscriber'], $secured); // owner company (CloudHawk) only
$router->post  ('/license/request',              [PlanController::class, 'requestPlan'],   $secured);
$router->delete('/license/request',              [PlanController::class, 'cancelRequest'], $secured);
$router->post  ('/license/requests/{id}/reject', [PlanController::class, 'rejectRequest'], $secured);
$router->post  ('/license/requests/{id}/approve',[PlanController::class, 'approveRequest'], $secured);
$router->get   ('/license/payments',             [PlanController::class, 'payments'], $auth);
$router->get   ('/platform/payments',            [PlanController::class, 'payments'], $auth);
$router->put   ('/platform/account',             [PlatformController::class, 'updateAccount'], $secured);
$router->post  ('/platform/account/photo',       [PlatformController::class, 'updateAccountPhoto'], $secured);
$router->delete('/license/subscribers/{id}',     [AuthController::class, 'deleteSubscriber'], $secured);
$router->delete('/platform/companies/{id}',      [PlatformController::class, 'destroy'], $secured);
$router->get   ('/payment-settings',             [PlanController::class, 'paymentSettings'], $auth);
$router->post  ('/plans/payment-settings',       [PlanController::class, 'savePaymentSettings'], $secured);
$router->post  ('/plans/payment-settings/test-email',    [PlanController::class, 'testEmail'], $secured);
$router->post  ('/platform/payment-settings/test-email', [PlanController::class, 'testEmail'], $secured);
$router->get   ('/platform/payment-settings',    [PlanController::class, 'paymentSettings'], $auth);
$router->post  ('/platform/payment-settings',    [PlanController::class, 'savePaymentSettings'], $secured);
$router->post  ('/platform/plan-requests/{id}/approve', [PlanController::class, 'approveRequest'], $secured);
$router->post  ('/platform/plan-requests/{id}/reject',  [PlanController::class, 'rejectRequest'],  $secured);

// ---- Plans (price list): public list + management (Super Admin / CloudHawk admin) ----
$router->get   ('/plans',             [PlanController::class, 'index']);
$router->get   ('/plans/manage',      [PlanController::class, 'manage'],  $auth);
$router->post  ('/plans/manage',      [PlanController::class, 'store'],   $secured);
$router->put   ('/plans/manage/{id}', [PlanController::class, 'update'],  $secured);
$router->delete('/plans/manage/{id}', [PlanController::class, 'destroy'], $secured);
$router->get   ('/platform/plans',      [PlanController::class, 'manage'],  $auth);
$router->post  ('/platform/plans',      [PlanController::class, 'store'],   $secured);
$router->put   ('/platform/plans/{id}', [PlanController::class, 'update'],  $secured);
$router->delete('/platform/plans/{id}', [PlanController::class, 'destroy'], $secured);
$router->post  ('/platform/plan-requests/{id}/reject', [PlanController::class, 'rejectRequest'], $secured);

// ---- Lookups ----
$router->get('/lookups', [SettingsController::class, 'lookups'], $auth);

// ---- Dashboards ----
$router->get('/dashboard/admin',      [DashboardController::class, 'admin'],     $auth);
$router->get('/dashboard/employee',   [DashboardController::class, 'employee'],  $auth);
$router->get('/dashboard/live-board', [DashboardController::class, 'liveBoard'], $auth);

// ---- Employees ----
$router->get   ('/employees',              [EmployeeController::class, 'index'],     $auth);
$router->post  ('/employees',              [EmployeeController::class, 'store'],     $secured);
$router->post  ('/employees/import',       [EmployeeController::class, 'import'],    $secured);
$router->get   ('/employees/{id}',         [EmployeeController::class, 'show'],      $auth);
$router->put   ('/employees/{id}',         [EmployeeController::class, 'update'],    $secured);
$router->delete('/employees/{id}',         [EmployeeController::class, 'destroy'],   $secured);
$router->patch ('/employees/{id}/status',  [EmployeeController::class, 'setStatus'], $secured);

// ---- Departments ----
$router->get   ('/departments',      [DepartmentController::class, 'index'],   $auth);
$router->post  ('/departments',      [DepartmentController::class, 'store'],   $secured);
$router->put   ('/departments/{id}', [DepartmentController::class, 'update'],  $secured);
$router->delete('/departments/{id}', [DepartmentController::class, 'destroy'], $secured);

// ---- Designations ----
$router->get   ('/designations',      [DesignationController::class, 'index'],   $auth);
$router->post  ('/designations',      [DesignationController::class, 'store'],   $secured);
$router->put   ('/designations/{id}', [DesignationController::class, 'update'],  $secured);
$router->delete('/designations/{id}', [DesignationController::class, 'destroy'], $secured);

// ---- Attendance ----
$router->get ('/attendance/today',     [AttendanceController::class, 'today'],    $auth);
$router->get ('/attendance/history',   [AttendanceController::class, 'history'],  $auth);
$router->get ('/attendance/calendar',  [AttendanceController::class, 'calendar'], $auth);
$router->get ('/attendance/locations', [EmployeeController::class, 'locations'],  $auth);
$router->post('/attendance/check-in',  [AttendanceController::class, 'checkIn'],  $secured);
$router->post('/attendance/check-out', [AttendanceController::class, 'checkOut'], $secured);
$router->post('/attendance/activity',  [AttendanceController::class, 'activity'], $secured);
$router->post('/attendance/network-check', [AttendanceController::class, 'networkCheck'], $secured);
$router->get ('/attendance/live',          [AttendanceController::class, 'live'],          $auth);
$router->post('/attendance/rest-start',    [AttendanceController::class, 'restStart'],     $secured);
$router->post('/attendance/rest-end',      [AttendanceController::class, 'restEnd'],       $secured);
$router->post('/attendance/overtime-start',[AttendanceController::class, 'overtimeStart'], $secured);
$router->post('/attendance/logout',        [AttendanceController::class, 'logout'],        $secured);

// ---- Daily work plan (task checklist tied to attendance) ----
$router->get   ('/work-plan',      [WorkPlanController::class, 'index'],   $auth);
$router->post  ('/work-plan',      [WorkPlanController::class, 'store'],   $secured);
$router->patch ('/work-plan/{id}', [WorkPlanController::class, 'toggle'],  $secured);
$router->delete('/work-plan/{id}', [WorkPlanController::class, 'destroy'], $secured);

// ---- HR: Recruitment (jobs + candidate pipeline) ----
$router->get   ('/jobs',                 [RecruitmentController::class, 'jobs'],             $auth);
$router->post  ('/jobs',                 [RecruitmentController::class, 'storeJob'],         $secured);
$router->put   ('/jobs/{id}',            [RecruitmentController::class, 'updateJob'],        $secured);
$router->delete('/jobs/{id}',            [RecruitmentController::class, 'destroyJob'],       $secured);
$router->get   ('/candidates',           [RecruitmentController::class, 'candidates'],       $auth);
$router->post  ('/candidates',           [RecruitmentController::class, 'storeCandidate'],   $secured);
$router->put   ('/candidates/{id}',      [RecruitmentController::class, 'updateCandidate'],  $secured);
$router->patch ('/candidates/{id}/stage',[RecruitmentController::class, 'moveCandidate'],    $secured);
$router->delete('/candidates/{id}',      [RecruitmentController::class, 'destroyCandidate'], $secured);

// ---- HR: Onboarding ----
$router->get   ('/onboarding',          [OnboardingController::class, 'index'],    $auth);
$router->get   ('/onboarding/overview', [OnboardingController::class, 'overview'], $auth);
$router->post  ('/onboarding',          [OnboardingController::class, 'store'],    $secured);
$router->patch ('/onboarding/{id}',     [OnboardingController::class, 'toggle'],   $secured);
$router->delete('/onboarding/{id}',     [OnboardingController::class, 'destroy'],  $secured);

// ---- HR: Performance / Appraisals ----
$router->get   ('/appraisals',             [AppraisalController::class, 'index'],      $auth);
$router->post  ('/appraisals',             [AppraisalController::class, 'store'],      $secured);
$router->patch ('/appraisals/{id}/self',   [AppraisalController::class, 'selfReview'], $secured);
$router->patch ('/appraisals/{id}/review', [AppraisalController::class, 'review'],     $secured);
$router->delete('/appraisals/{id}',        [AppraisalController::class, 'destroy'],    $secured);

// ---- HR: Letters ----
$router->get   ('/hr-letters',          [HrLetterController::class, 'index'],    $auth);
$router->get   ('/hr-letters/template', [HrLetterController::class, 'template'], $auth);
$router->post  ('/hr-letters',              [HrLetterController::class, 'store'],   $secured);
$router->patch ('/hr-letters/{id}/approve', [HrLetterController::class, 'approve'], $secured);
$router->patch ('/hr-letters/{id}/reject',  [HrLetterController::class, 'reject'],  $secured);
$router->delete('/hr-letters/{id}',         [HrLetterController::class, 'destroy'], $secured);

// ---- HR: Assets ----
$router->get   ('/assets',              [AssetController::class, 'index'],        $auth);
$router->get   ('/assets/mine',         [AssetController::class, 'mine'],         $auth);
$router->get   ('/assets/{id}/history', [AssetController::class, 'history'],      $auth);
$router->post  ('/assets',              [AssetController::class, 'store'],        $secured);
$router->put   ('/assets/{id}',         [AssetController::class, 'update'],       $secured);
$router->delete('/assets/{id}',         [AssetController::class, 'destroy'],      $secured);
$router->post  ('/assets/{id}/assign',  [AssetController::class, 'assign'],       $secured);
$router->post  ('/assets/{id}/return',  [AssetController::class, 'returnAsset'],  $secured);

// ---- Leaves ----
$router->get  ('/leaves',             [LeaveController::class, 'index'],   $auth);
$router->get  ('/leaves/types',       [LeaveController::class, 'types'],   $auth);
$router->get  ('/leaves/balance',     [LeaveController::class, 'balance'], $auth);
$router->post ('/leaves',             [LeaveController::class, 'store'],   $secured);
$router->patch('/leaves/{id}/approve',[LeaveController::class, 'approve'], $secured);
$router->patch('/leaves/{id}/reject', [LeaveController::class, 'reject'],  $secured);
$router->patch('/leaves/{id}/cancel', [LeaveController::class, 'cancel'],  $secured);
// Leave types CRUD (admin)
$router->post  ('/leave-types',      [LeaveController::class, 'storeType'],   $secured);
$router->put   ('/leave-types/{id}', [LeaveController::class, 'updateType'],  $secured);
$router->delete('/leave-types/{id}', [LeaveController::class, 'destroyType'], $secured);

// Monthly office (revenue) targets — admin CRUD
$router->get   ('/monthly-targets',      [MonthlyTargetController::class, 'index'],   $auth);
$router->get   ('/monthly-targets/{id}/history', [MonthlyTargetController::class, 'history'], $auth);
$router->post  ('/monthly-targets',      [MonthlyTargetController::class, 'store'],   $secured);
$router->patch ('/monthly-targets/{id}', [MonthlyTargetController::class, 'update'],  $secured);
$router->delete('/monthly-targets/{id}', [MonthlyTargetController::class, 'destroy'], $secured);

// ---- Unified approval queue (all pending items across modules) ----
$router->get ('/approvals', [ApprovalCenterController::class, 'index'], $auth);
// Late check-in approval (chosen employees only)
$router->get  ('/late-approval/users',        [LateApprovalController::class, 'users'],     $auth);
$router->put  ('/late-approval/users',        [LateApprovalController::class, 'saveUsers'], $secured);
$router->patch('/late-approval/{id}/approve', [LateApprovalController::class, 'approve'],   $secured);
$router->patch('/late-approval/{id}/reject',  [LateApprovalController::class, 'reject'],    $secured);

// ---- Change requests (Super-Admin approval of HR edits) ----
$router->get ('/change-requests',              [ChangeRequestController::class, 'index'],   $auth);
$router->post('/change-requests/{id}/approve', [ChangeRequestController::class, 'approve'], $secured);
$router->post('/change-requests/{id}/reject',  [ChangeRequestController::class, 'reject'],  $secured);

// ---- Reports ----
$router->get('/reports/overview',   [ReportController::class, 'overview'],   $auth);
$router->get('/reports/daily',      [ReportController::class, 'daily'],      $auth);
$router->get('/reports/monthly',    [ReportController::class, 'monthly'],    $auth);
$router->get('/reports/employee',   [ReportController::class, 'employee'],   $auth);
$router->get('/reports/department', [ReportController::class, 'department'], $auth);
$router->get('/reports/late',       [ReportController::class, 'late'],       $auth);
$router->get('/reports/leave',      [ReportController::class, 'leave'],      $auth);

// ---- Notifications ----
$router->get  ('/notifications',      [NotificationController::class, 'index'],    $auth);
$router->patch('/notifications/read', [NotificationController::class, 'markRead'], $secured);

// ---- Profile (self) ----
$router->get   ('/profile',      [ProfileController::class, 'show'],       $auth);
$router->put   ('/profile',      [ProfileController::class, 'update'],     $secured);
$router->post  ('/profile/face', [ProfileController::class, 'enrollFace'], $secured);
$router->delete('/profile/face', [ProfileController::class, 'removeFace'], $secured);
$router->post  ('/profile/signature', [ProfileController::class, 'saveSignature'], $secured);

// ---- Documents ----
$router->get   ('/documents',      [DocumentController::class, 'index'],   $auth);
$router->post  ('/documents',      [DocumentController::class, 'store'],   $secured);
$router->delete('/documents/{id}', [DocumentController::class, 'destroy'], $secured);

// ---- Payroll ----
$router->get('/payroll', [PayrollController::class, 'index'], $auth);
$router->put('/payroll/{user_id}', [PayrollController::class, 'saveOverride'], $secured);

// ---- Celebrations (birthdays / anniversaries) ----
$router->get('/celebrations', [CelebrationController::class, 'index'], $auth);

// ---- Clients / Customers ----
$router->get   ('/clients',      [ClientController::class, 'index'],   $auth);
$router->post  ('/clients',      [ClientController::class, 'store'],   $secured);
$router->put   ('/clients/{id}', [ClientController::class, 'update'],  $secured);
$router->delete('/clients/{id}', [ClientController::class, 'destroy'], $secured);

// ---- Purchases (office expenses) ----
$router->get   ('/purchases',      [PurchaseController::class, 'index'],   $auth);
$router->post  ('/purchases',      [PurchaseController::class, 'store'],   $secured);
$router->put   ('/purchases/{id}', [PurchaseController::class, 'update'],  $secured);
$router->delete('/purchases/{id}', [PurchaseController::class, 'destroy'], $secured);

// ---- Notice Board ----
$router->get   ('/announcements',      [AnnouncementController::class, 'index'],   $auth);
$router->post  ('/announcements',      [AnnouncementController::class, 'store'],   $secured);
$router->put   ('/announcements/{id}', [AnnouncementController::class, 'update'],  $secured);
$router->delete('/announcements/{id}', [AnnouncementController::class, 'destroy'], $secured);

// ---- Expense / Reimbursement claims ----
$router->get   ('/expenses',             [ExpenseController::class, 'index'],   $auth);
$router->post  ('/expenses',             [ExpenseController::class, 'store'],   $secured);
$router->patch ('/expenses/{id}/approve',[ExpenseController::class, 'approve'], $secured);
$router->patch ('/expenses/{id}/reject', [ExpenseController::class, 'reject'],  $secured);
$router->delete('/expenses/{id}',        [ExpenseController::class, 'destroy'], $secured);

// ---- Tasks / To-Do ----
$router->get   ('/tasks',            [TaskController::class, 'index'],     $auth);
$router->post  ('/tasks',            [TaskController::class, 'store'],     $secured);
$router->patch ('/tasks/{id}/status',[TaskController::class, 'setStatus'], $secured);
$router->put   ('/tasks/{id}',       [TaskController::class, 'update'],    $secured);
$router->delete('/tasks/{id}',       [TaskController::class, 'destroy'],   $secured);

// ---- Help Desk tickets ----
$router->get   ('/tickets',      [TicketController::class, 'index'],   $auth);
$router->post  ('/tickets',      [TicketController::class, 'store'],   $secured);
$router->patch ('/tickets/{id}', [TicketController::class, 'update'],  $secured);
$router->delete('/tickets/{id}', [TicketController::class, 'destroy'], $secured);

// ---- Meetings ----
$router->get   ('/meetings',             [MeetingController::class, 'index'],   $auth);
$router->get   ('/meetings/{id}',        [MeetingController::class, 'show'],    $auth);
$router->post  ('/meetings',             [MeetingController::class, 'store'],   $secured);
$router->put   ('/meetings/{id}',        [MeetingController::class, 'update'],  $secured);
$router->delete('/meetings/{id}',        [MeetingController::class, 'destroy'], $secured);
$router->patch ('/meetings/{id}/respond',[MeetingController::class, 'respond'], $secured);
$router->patch ('/meetings/{id}/cancel', [MeetingController::class, 'cancel'],  $secured);
$router->post  ('/meetings/{id}/attend', [MeetingController::class, 'attend'],  $secured);

// ---- Internal messaging (Teams-like chat: DMs + groups, presence, pin) ----
$router->get   ('/messages/conversations', [MessageController::class, 'conversations'], $auth);
$router->get   ('/messages/unread',        [MessageController::class, 'unread'],        $auth);
$router->post  ('/messages/groups',        [MessageController::class, 'createGroup'],   $secured);
$router->get   ('/messages/groups/{id}',   [MessageController::class, 'groupThread'],   $auth);
$router->patch ('/messages/groups/{id}',       [MessageController::class, 'updateGroup'], $secured);
$router->post  ('/messages/groups/{id}/photo', [MessageController::class, 'groupPhoto'],  $secured);
$router->delete('/messages/groups/{id}',       [MessageController::class, 'deleteGroup'], $secured);
$router->get   ('/messages/{id}',          [MessageController::class, 'thread'],        $auth);
$router->post  ('/messages',               [MessageController::class, 'store'],         $secured);
$router->patch ('/messages/{id}/read',     [MessageController::class, 'markRead'],      $secured);
$router->patch ('/messages/{id}/pin',      [MessageController::class, 'pin'],           $secured);
$router->patch ('/messages/{id}',          [MessageController::class, 'update'],        $secured);

// ---- Chat stickers (create / save / send by reference) ----
$router->get   ('/stickers',      [StickerController::class, 'index'],   $auth);
$router->post  ('/stickers',      [StickerController::class, 'store'],   $secured);
$router->delete('/stickers/{id}', [StickerController::class, 'destroy'], $secured);

// ---- Security (admin) ----
$router->get   ('/security/login-history', [SecurityController::class, 'loginHistory'],       $auth);
$router->get   ('/security/activity-logs', [SecurityController::class, 'activityLogs'],       $auth);
$router->get   ('/security/sessions',      [SecurityController::class, 'activeSessions'],     $auth);
$router->delete('/security/login-history', [SecurityController::class, 'deleteLoginHistory'], $secured);
$router->delete('/security/activity-logs', [SecurityController::class, 'deleteActivityLogs'], $secured);

// ---- Holidays ----
$router->get   ('/holidays',      [HolidayController::class, 'index'],   $auth);
$router->get   ('/holidays/manage', [HolidayController::class, 'manage'], $auth);
$router->post  ('/holidays',      [HolidayController::class, 'store'],   $secured);
$router->put   ('/holidays/{id}', [HolidayController::class, 'update'],  $secured);
$router->delete('/holidays/{id}', [HolidayController::class, 'destroy'], $secured);

// ---- Shifts ----
$router->get   ('/shifts',      [ShiftController::class, 'index'],   $auth);
$router->post  ('/shifts',      [ShiftController::class, 'store'],   $secured);
$router->put   ('/shifts/{id}', [ShiftController::class, 'update'],  $secured);
$router->delete('/shifts/{id}', [ShiftController::class, 'destroy'], $secured);

// ---- Team (manager view) ----
$router->get('/team', [EmployeeController::class, 'team'], $auth);

// ---- Regularizations ----
$router->get  ('/regularizations',             [RegularizationController::class, 'index'],   $auth);
$router->post ('/regularizations',             [RegularizationController::class, 'store'],   $secured);
$router->patch('/regularizations/{id}/approve',[RegularizationController::class, 'approve'],  $secured);
$router->patch('/regularizations/{id}/reject', [RegularizationController::class, 'reject'],   $secured);

// ---- Permissions (short pre-approved attendance exception) ----
$router->get  ('/permissions',             [PermissionController::class, 'index'],   $auth);
$router->post ('/permissions',             [PermissionController::class, 'store'],   $secured);
$router->patch('/permissions/{id}/approve',[PermissionController::class, 'approve'], $secured);
$router->patch('/permissions/{id}/reject', [PermissionController::class, 'reject'],  $secured);

// ---- Settings & Geofences ----
$router->get   ('/settings',       [SettingsController::class, 'index'],           $auth);
$router->put   ('/settings',       [SettingsController::class, 'update'],          $secured);
$router->get   ('/geofences',      [SettingsController::class, 'geofences'],       $auth);
$router->post  ('/geofences',      [SettingsController::class, 'storeGeofence'],   $secured);
$router->delete('/geofences/{id}', [SettingsController::class, 'destroyGeofence'], $secured);

$router->dispatch(new Request());
