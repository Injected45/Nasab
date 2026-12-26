<?php

use App\Http\Controllers\Api\V1\AuditLogController;
use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\ChangeRequestController;
use App\Http\Controllers\Api\V1\ChatController;
use App\Http\Controllers\Api\V1\DocumentController;
use App\Http\Controllers\Api\V1\EventController;
use App\Http\Controllers\Api\V1\ExportController;
use App\Http\Controllers\Api\V1\MarriageController;
use App\Http\Controllers\Api\V1\MeController;
use App\Http\Controllers\Api\V1\MergeController;
use App\Http\Controllers\Api\V1\NarrationController;
use App\Http\Controllers\Api\V1\OfflineController;
use App\Http\Controllers\Api\V1\PersonImageController;
use App\Http\Controllers\Api\V1\PersonController;
use App\Http\Controllers\Api\V1\SettingController;
use App\Http\Controllers\Api\V1\StatsController;
use App\Http\Controllers\Api\V1\SuggestionController;
use App\Http\Controllers\Api\V1\TreeController;
use App\Http\Controllers\Api\V1\UserController;
use App\Http\Middleware\Idempotency;
use App\Http\Middleware\RecordLastSeen;
use Illuminate\Support\Facades\Route;

Route::prefix('v1')->group(function () {
    Route::get('health', fn () => ['status' => 'ok']);
    Route::middleware('throttle:sign-in')->group(function () {
        Route::post('auth/code', [AuthController::class, 'code']);
        Route::post('auth/verify', [AuthController::class, 'verify']);
        Route::post('auth/login', [AuthController::class, 'login']);
    });
    Route::get('narrations/{person}', [NarrationController::class, 'stream'])
        ->whereNumber('person')->middleware('signed')->name('narrations.stream');
    Route::get('person-images/{image}', [PersonImageController::class, 'stream'])
        ->whereNumber('image')->middleware('signed')->name('person-images.stream');
    Route::get('exports/{export}/download', [ExportController::class, 'download'])
        ->whereNumber('export')->middleware('signed')->name('exports.download');
    Route::get('document-files/{document}', [DocumentController::class, 'stream'])
        ->whereNumber('document')->middleware('signed')->name('documents.stream');
    Route::get('chat-voice/{message}', [ChatController::class, 'stream'])
        ->whereNumber('message')->middleware('signed')->name('chat.voice');
    Route::get('chat-image/{message}', [ChatController::class, 'imageStream'])
        ->whereNumber('message')->middleware('signed')->name('chat.image');

    Route::middleware(['auth:sanctum', RecordLastSeen::class, Idempotency::class])->group(function () {
        Route::post('auth/logout', [AuthController::class, 'logout']);
        Route::get('me', [MeController::class, 'show']);

        Route::get('tree/snapshot', [TreeController::class, 'snapshot']);
        Route::get('tree/changes', [TreeController::class, 'changes']);

        Route::get('offline', OfflineController::class);
        // Their own limit: filling a new phone must not use up the one for its work.
        Route::withoutMiddleware('throttle:api')->middleware('throttle:files')->group(function () {
            Route::get('persons/{person}/narration/file', [NarrationController::class, 'file'])->whereNumber('person');
            Route::get('person-images/{image}/file', [PersonImageController::class, 'file'])->whereNumber('image');
            Route::get('documents/{document}/file', [DocumentController::class, 'file'])->whereNumber('document');
        });

        Route::get('persons/search', [PersonController::class, 'search']);
        Route::get('persons/{id}', [PersonController::class, 'show'])->whereNumber('id');
        Route::post('persons', [PersonController::class, 'store']);
        Route::put('persons/{person}', [PersonController::class, 'update'])->whereNumber('person');
        Route::delete('persons/{person}', [PersonController::class, 'destroy'])->whereNumber('person');
        Route::post('persons/{person}/father', [PersonController::class, 'addFather'])->whereNumber('person');
        Route::post('persons/{person}/marriages', [MarriageController::class, 'store'])->whereNumber('person');
        Route::put('marriages/{marriage}', [MarriageController::class, 'update'])->whereNumber('marriage');
        Route::delete('marriages/{marriage}', [MarriageController::class, 'destroy'])->whereNumber('marriage');
        Route::post('persons/{person}/merge', MergeController::class)->whereNumber('person');
        Route::post('persons/{person}/narration', [NarrationController::class, 'store'])->whereNumber('person');
        Route::delete('persons/{person}/narration', [NarrationController::class, 'destroy'])->whereNumber('person');
        Route::post('persons/{person}/images', [PersonImageController::class, 'store'])->whereNumber('person');
        Route::delete('persons/{person}/images/{image}', [PersonImageController::class, 'destroy'])->whereNumber(['person', 'image']);

        // «الوثائق والمصادر»: every account reads them; the super admin writes.
        Route::get('documents', [DocumentController::class, 'index']);
        Route::post('documents', [DocumentController::class, 'store']);
        Route::put('documents/{document}', [DocumentController::class, 'update'])->whereNumber('document');
        Route::delete('documents/{document}', [DocumentController::class, 'destroy'])->whereNumber('document');

        Route::get('change-requests', [ChangeRequestController::class, 'index']);
        Route::get('change-requests/count', [ChangeRequestController::class, 'count']);
        Route::post('change-requests/{id}/approve', [ChangeRequestController::class, 'approve'])->whereNumber('id');
        Route::post('change-requests/{id}/reject', [ChangeRequestController::class, 'reject'])->whereNumber('id');

        Route::get('events', [EventController::class, 'index']);
        Route::post('events', [EventController::class, 'store']);
        Route::delete('events/{event}', [EventController::class, 'destroy'])->whereNumber('event');

        Route::get('suggestions', [SuggestionController::class, 'index']);
        Route::post('suggestions', [SuggestionController::class, 'store']);
        Route::put('suggestions/{suggestion}', [SuggestionController::class, 'update'])->whereNumber('suggestion');

        Route::get('settings', [SettingController::class, 'show']);
        Route::put('settings', [SettingController::class, 'update']);

        Route::get('stats/locations', [StatsController::class, 'locations']);

        Route::post('exports', [ExportController::class, 'store']);
        Route::get('exports/{export}', [ExportController::class, 'show'])->whereNumber('export');

        Route::get('audit-logs', [AuditLogController::class, 'index']);

        Route::get('users', [UserController::class, 'index']);
        Route::post('users', [UserController::class, 'store']);
        Route::put('users/{user}', [UserController::class, 'update'])->whereNumber('user');
        Route::delete('users/{user}', [UserController::class, 'destroy'])->whereNumber('user');
        Route::get('users/{user}/activity', [UserController::class, 'activity'])->whereNumber('user');

        // المحادثات: polled every second or two while open, so a limit of its own.
        Route::prefix('chat')->withoutMiddleware('throttle:api')->middleware('throttle:chat')->group(function () {
            Route::get('messages', [ChatController::class, 'index']);
            Route::post('messages', [ChatController::class, 'store']);
            Route::post('messages/delete', [ChatController::class, 'destroyMany']);
            Route::delete('messages/{message}', [ChatController::class, 'destroy'])->whereNumber('message');
            Route::get('messages/{message}/voice', [ChatController::class, 'voice'])->whereNumber('message');
            Route::get('messages/{message}/voice-url', [ChatController::class, 'voiceUrl'])->whereNumber('message');
            Route::get('messages/{message}/image', [ChatController::class, 'image'])->whereNumber('message');
            Route::get('board', [ChatController::class, 'board']);
            Route::delete('board', [ChatController::class, 'clearAll']);
            Route::delete('board/{user}', [ChatController::class, 'clearThread'])->whereNumber('user');
            Route::get('direct', [ChatController::class, 'direct']);
            Route::get('peers', [ChatController::class, 'peers']);
            Route::get('unread', [ChatController::class, 'unread']);
        });
    });
});
