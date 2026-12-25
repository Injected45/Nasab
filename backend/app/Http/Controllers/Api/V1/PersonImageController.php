<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\PersonResource;
use App\Models\Person;
use App\Models\PersonImage;
use App\Services\AuditLogger;
use App\Services\PersonPermissions;
use App\Services\TreeScope;
use App\Services\TreeVersion;
use App\Support\Pictures;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpFoundation\Response;

/**
 * Pictures kept as sources for a person: a page of a book or magazine
 * (private disk, signed expiring URLs, like the narrations).
 */
class PersonImageController extends Controller
{
    /** Shares the narrations disk, so the same backup and storage settings cover it. */
    public const DISK = NarrationController::DISK;

    public const MAX_PER_PERSON = 20;

    public function __construct(
        private readonly PersonPermissions $perms,
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
    ) {}

    public function store(Request $request, Person $person): PersonResource
    {
        $this->authorizeDirect($request, $person);
        $data = $request->validate([
            'file' => ['required', 'file', 'mimes:jpg,jpeg,png,webp', 'max:15360'],
            'title' => ['required', 'string', 'max:150'],
        ]);

        $path = $request->file('file')->store("persons/{$person->id}/images", self::DISK);

        try {
            $this->write($request, $person, 'image.uploaded', function (Person $p) use ($request, $data, $path) {
                if (PersonImage::query()->where('person_id', $p->id)->count() >= self::MAX_PER_PERSON) {
                    throw ValidationException::withMessages(['file' => 'بلغ هذا السجل الحد الأقصى: 20 صورة.']);
                }
                $image = PersonImage::create([
                    'person_id' => $p->id,
                    'path' => $path,
                    'title' => $data['title'],
                    'created_by' => $request->user()->id,
                ]);

                return [null, ['image_id' => $image->id, 'title' => $image->title]];
            });
        } catch (\Throwable $e) {
            Pictures::delete($path);
            throw $e;
        }
        // The light copies for reading and for the card, once the write is final.
        DB::afterCommit(fn () => Pictures::prepare($path));

        return new PersonResource($person->fresh());
    }

    public function destroy(Request $request, Person $person, PersonImage $image): PersonResource
    {
        $this->authorizeDirect($request, $person);
        abort_if($image->person_id !== $person->id, 404);

        $this->write($request, $person, 'image.deleted', function () use ($image) {
            $before = ['image_id' => $image->id, 'title' => $image->title];
            $image->delete();

            return [$before, null];
        });
        // Not before the write is final: a keyed one commits after this returns.
        DB::afterCommit(fn () => Pictures::delete($image->path));

        return new PersonResource($person->fresh());
    }

    /**
     * The same picture for the signed-in app, which keeps it for use offline:
     * `?size=thumb` for the card, `original` as it was uploaded, else the
     * reading copy ([Pictures]).
     */
    public function file(Request $request, PersonImage $image, TreeScope $scopes): Response
    {
        abort_if($image->person === null, 404);
        abort_unless($scopes->sees($request->user(), $image->person_id), 403, PersonPermissions::OUT_OF_SIGHT);

        return NarrationController::send(Pictures::pathFor($image->path, Pictures::size($request->query('size'))));
    }

    /** Reached through a temporary signed URL (route middleware `signed`). */
    public function stream(Request $request, PersonImage $image): Response
    {
        abort_if($image->person === null, 404);

        return Pictures::stream($image->path, Pictures::size($request->query('size')));
    }

    /** One tree write: transaction, version bump, tree version, audit row. */
    private function write(Request $request, Person $person, string $action, \Closure $change): void
    {
        DB::transaction(function () use ($request, $person, $action, $change) {
            $p = Person::query()->lockForUpdate()->findOrFail($person->id);
            [$before, $after] = $change($p);
            $p->version++;
            $this->versions->touch($p);
            $p->save();
            $this->audit->log($request->user(), $action, $p, before: $before, after: $after);
        });
    }

    private function authorizeDirect(Request $request, Person $person): void
    {
        $d = $this->perms->canModify($request->user(), $person);
        if (! $d->ok) {
            abort(403, $d->reason);
        }
        if (! $d->direct) {
            abort(403, 'رفع صور المصادر متاح للمشرفين والإدارة.');
        }
    }
}
