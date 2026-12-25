<?php

namespace App\Http\Resources;

use App\Models\Document;
use App\Services\TreeScope;
use App\Support\Pictures;
use App\Support\ScopeSet;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * One document. Every account reads it (owner, 2026-12-24: «ليراه
 * الأعضاء»), but of the persons it names only those the account sees, by id.
 * `url` (the reading copy) and `thumb_url` are signed and last 30 to 60
 * minutes (the web keeps no files; [Pictures]).
 *
 * @mixin Document
 */
class DocumentResource extends JsonResource
{
    public static $wrap = null;

    public function toArray(Request $request): array
    {
        return [
            ...self::row($this->resource, $request),
            'url' => Pictures::link('documents.stream', ['document' => $this->id]),
            'thumb_url' => Pictures::link('documents.stream', ['document' => $this->id], Pictures::THUMB),
        ];
    }

    /** What the device keeps (`/offline`): no link, which would change with every request. */
    public static function row(Document $d, Request $request): array
    {
        return [
            'id' => $d->id,
            'title' => $d->title,
            'note' => $d->note,
            'ext' => pathinfo($d->path, PATHINFO_EXTENSION),
            'person_ids' => self::personIds($d, $request),
            'created_at' => $d->created_at?->toIso8601String(),
        ];
    }

    /** The persons it names that are in the tree and in the account's sight. */
    public static function personIds(Document $d, Request $request): array
    {
        $scope = self::scope($request);

        return $d->persons
            ->filter(fn ($p) => $p->deleted_at === null && ($scope === null || $scope->hasPerson($p->id)))
            ->pluck('id')
            ->sort()
            ->values()
            ->all();
    }

    /** Worked out once per request: a list names many documents. */
    private static function scope(Request $request): ?ScopeSet
    {
        if (! $request->attributes->has('documents.scope')) {
            $request->attributes->set('documents.scope', app(TreeScope::class)->for($request->user()));
        }

        return $request->attributes->get('documents.scope');
    }
}
