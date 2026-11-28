<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Jobs\GenerateExport;
use App\Models\Export;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use Symfony\Component\HttpFoundation\StreamedResponse;

/** Server-generated exports (Design Decision D6). */
class ExportController extends Controller
{
    public function store(Request $request): JsonResponse
    {
        $data = $request->validate(['format' => ['required', 'in:json,gedcom']]);
        $export = Export::query()->create([
            'user_id' => $request->user()->id,
            'format' => $data['format'],
            'status' => 'queued',
        ]);
        GenerateExport::dispatch($export->id);

        return response()->json(['id' => $export->id, 'status' => 'queued'], 202);
    }

    public function show(Request $request, Export $export): JsonResponse
    {
        if ($export->user_id !== $request->user()->id) {
            abort(403, 'هذا التصدير يخص مستخدماً آخر.');
        }

        return response()->json([
            'id' => $export->id,
            'format' => $export->format,
            'status' => $export->status,
            'download_url' => $export->status === 'done'
                ? URL::temporarySignedRoute('exports.download', now()->addMinutes(15), ['export' => $export->id])
                : null,
            'error' => $export->status === 'failed' ? 'تعذر إنشاء الملف، حاول مرة أخرى.' : null,
        ]);
    }

    /** Reached through a temporary signed URL. */
    public function download(Export $export): StreamedResponse
    {
        abort_unless($export->status === 'done' && $export->path !== null, 404);
        $ext = $export->format === 'gedcom' ? 'ged' : 'json';

        return Storage::disk(GenerateExport::DISK)->download($export->path, "nasab-baraas-{$export->id}.{$ext}");
    }
}
