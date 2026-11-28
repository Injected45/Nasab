<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Models\Setting;
use App\Services\AuditLogger;
use App\Services\TreeVersion;
use App\Support\SensitiveFields;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class SettingController extends Controller
{
    public function show(): JsonResponse
    {
        return response()->json(self::payload());
    }

    public function update(Request $request, TreeVersion $versions, AuditLogger $audit): JsonResponse
    {
        if (! $request->user()->isSuperAdmin()) {
            abort(403, 'تعديل الإعدادات متاح للإدارة العليا فقط.');
        }
        $data = $request->validate(['hide_sensitive_for_members' => ['required', 'boolean']]);

        DB::transaction(function () use ($request, $data, $versions, $audit) {
            $before = self::payload();
            Setting::put('hide_sensitive_for_members', (bool) $data['hide_sensitive_for_members']);
            // What members see changed without any row changing: deltas from
            // before this point cannot express it, so clients must reload.
            Setting::put(TreeVersion::RESET_KEY, $versions->bump());
            $audit->log($request->user(), 'settings.updated', 'settings', null, $before, self::payload());
        });
        SensitiveFields::flush();

        return response()->json(self::payload());
    }

    private static function payload(): array
    {
        return ['hide_sensitive_for_members' => (bool) Setting::get('hide_sensitive_for_members', true)];
    }
}
