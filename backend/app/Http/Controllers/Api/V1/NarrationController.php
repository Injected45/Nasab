<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\PersonResource;
use App\Models\Person;
use App\Services\AuditLogger;
use App\Services\PersonPermissions;
use App\Services\TreeScope;
use App\Services\TreeVersion;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/** Oral-history audio for a person (private disk, signed expiring URLs). */
class NarrationController extends Controller
{
    public const DISK = 'narrations';

    private const MIME_TYPES = 'audio/mpeg,audio/mp3,audio/mp4,audio/x-m4a,audio/aac,audio/ogg,audio/wav,audio/x-wav,audio/webm';

    public function __construct(
        private readonly PersonPermissions $perms,
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
    ) {}

    public function store(Request $request, Person $person): PersonResource
    {
        $this->authorizeDirect($request, $person);
        $data = $request->validate([
            'file' => ['required', 'file', 'mimetypes:'.self::MIME_TYPES, 'max:20480'],
            'title' => ['required', 'string', 'max:150'],
            'duration_sec' => ['nullable', 'integer', 'min:1', 'max:7200'],
        ]);

        $path = $request->file('file')->store("persons/{$person->id}", self::DISK);
        $duration = self::probeDuration(Storage::disk(self::DISK)->path($path)) ?? ($data['duration_sec'] ?? null);

        $old = $person->narration_path;
        $this->save($request, $person, 'narration.uploaded', [
            'narration_path' => $path,
            'narration_title' => $data['title'],
            'narration_duration_sec' => $duration,
        ]);
        if ($old !== null && $old !== $path) {
            $this->deleteWhenSaved($old);
        }

        return new PersonResource($person->fresh());
    }

    public function destroy(Request $request, Person $person): PersonResource
    {
        $this->authorizeDirect($request, $person);
        $old = $person->narration_path;
        $this->save($request, $person, 'narration.deleted', [
            'narration_path' => null,
            'narration_title' => null,
            'narration_duration_sec' => null,
        ]);
        if ($old !== null) {
            $this->deleteWhenSaved($old);
        }

        return new PersonResource($person->fresh());
    }

    /** The same recording for the signed-in app, which keeps it for use offline. */
    public function file(Request $request, Person $person, TreeScope $scopes): Response
    {
        abort_unless($scopes->sees($request->user(), $person->id), 403, PersonPermissions::OUT_OF_SIGHT);
        abort_if($person->narration_path === null, 404);

        return self::send($person->narration_path);
    }

    /** A file of this disk, whatever the disk is, under the caller's own sign-in. */
    public static function send(string $path): Response
    {
        $disk = Storage::disk(self::DISK);
        abort_unless($disk->exists($path), 404);

        return $disk->response($path);
    }

    /** Not before the write is final: a keyed one commits after the controller returns. */
    private function deleteWhenSaved(string $path): void
    {
        DB::afterCommit(fn () => Storage::disk(self::DISK)->delete($path));
    }

    /** Reached through a temporary signed URL (route middleware `signed`). */
    public function stream(Person $person): Response
    {
        abort_if($person->narration_path === null, 404);
        $disk = Storage::disk(self::DISK);
        abort_unless($disk->exists($person->narration_path), 404);

        if (config('filesystems.disks.'.self::DISK.'.driver') === 'local') {
            // BinaryFileResponse honours Range requests, so players can seek.
            return response()->file($disk->path($person->narration_path));
        }

        return redirect()->away($disk->temporaryUrl($person->narration_path, now()->addMinutes(30)));
    }

    private function save(Request $request, Person $person, string $action, array $fields): void
    {
        DB::transaction(function () use ($request, $person, $action, $fields) {
            $p = Person::query()->lockForUpdate()->findOrFail($person->id);
            $before = $p->only(array_keys($fields));
            $p->forceFill($fields);
            $p->version++;
            $this->versions->touch($p);
            $p->save();
            $this->audit->log($request->user(), $action, $p, before: $before, after: $fields);
        });
    }

    private function authorizeDirect(Request $request, Person $person): void
    {
        $d = $this->perms->canModify($request->user(), $person);
        if (! $d->ok) {
            abort(403, $d->reason);
        }
        if (! $d->direct) {
            abort(403, 'رفع المرويات متاح للمشرفين والإدارة.');
        }
    }

    private static function probeDuration(string $file): ?int
    {
        try {
            $info = (new \getID3)->analyze($file);
            $seconds = $info['playtime_seconds'] ?? null;

            return $seconds ? (int) round($seconds) : null;
        } catch (\Throwable) {
            return null;
        }
    }
}
