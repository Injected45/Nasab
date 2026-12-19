<?php

use App\Http\Middleware\Idempotency;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;
use Illuminate\Http\Exceptions\ThrottleRequestsException;
use Illuminate\Http\Request;
use Illuminate\Routing\Middleware\SubstituteBindings;
use Symfony\Component\HttpKernel\Exception\AccessDeniedHttpException;
use Symfony\Component\HttpKernel\Exception\NotFoundHttpException;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        web: __DIR__.'/../routes/web.php',
        api: __DIR__.'/../routes/api.php',
        commands: __DIR__.'/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        // API guests get a 401 JSON response, never a redirect to a login page.
        $middleware->redirectGuestsTo(fn (Request $request) => $request->is('api/*') ? null : '/');
        // Before the route finds its records: a repeated delete gets the first
        // answer again, not a 404 for what the first copy deleted.
        $middleware->prependToPriorityList(before: SubstituteBindings::class, prepend: Idempotency::class);
        // Global API limit (login has its own stricter limiter).
        $middleware->throttleApi('api');
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        $isApi = fn (Request $request) => $request->is('api/*');
        $exceptions->shouldRenderJsonWhen(fn (Request $request) => $isApi($request) || $request->expectsJson());

        // All API errors are returned in Arabic, matching the app's copy.
        $exceptions->render(function (AuthenticationException $e, Request $request) use ($isApi) {
            if ($isApi($request)) {
                return response()->json(['message' => 'يرجى تسجيل الدخول.'], 401);
            }
        });
        $exceptions->render(function (AccessDeniedHttpException $e, Request $request) use ($isApi) {
            if ($isApi($request)) {
                $msg = $e->getMessage();

                return response()->json([
                    'message' => ($msg === '' || $msg === 'This action is unauthorized.') ? 'غير مصرح لك بهذا الإجراء.' : $msg,
                ], 403);
            }
        });
        $exceptions->render(function (NotFoundHttpException $e, Request $request) use ($isApi) {
            if ($isApi($request)) {
                return response()->json(['message' => 'العنصر غير موجود.'], 404);
            }
        });
        $exceptions->render(function (ThrottleRequestsException $e, Request $request) use ($isApi) {
            if ($isApi($request)) {
                return response()->json(['message' => 'محاولات كثيرة، حاول لاحقاً.'], 429, $e->getHeaders());
            }
        });
    })->create();
