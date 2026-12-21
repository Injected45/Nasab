<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Symfony\Component\HttpFoundation\Response;

/**
 * Applies a write that carries an `Idempotency-Key` at most once per account.
 *
 * The app keeps what is saved without internet and sends it when the
 * connection returns. When only the answer was lost the app cannot know the
 * write went through and sends it again: without the key that would add the
 * same person twice. The key and the write commit together, so there is no
 * moment where one exists without the other; a refused write (4xx, 5xx) keeps
 * no key and may be corrected and sent again under the same one.
 */
class Idempotency
{
    public const HEADER = 'Idempotency-Key';

    public const REPLAYED = 'Idempotency-Replayed';

    private const TABLE = 'idempotency_keys';

    /** Answers are kept long enough for a phone that stays offline for weeks. */
    private const KEEP_DAYS = 90;

    public function handle(Request $request, Closure $next): Response
    {
        $key = $request->header(self::HEADER);
        if ($key === null || $request->isMethodSafe()) {
            return $next($request);
        }
        if (! Str::isUuid($key)) {
            return response()->json(['message' => 'معرّف الطلب غير صالح.'], 422);
        }
        $row = ['user_id' => $request->user()->id, 'key' => Str::lower($key)];

        DB::beginTransaction();
        try {
            try {
                // A second copy of the same write waits here for the first to commit.
                DB::table(self::TABLE)->insert([
                    ...$row,
                    'method' => $request->method(),
                    'path' => $request->path(),
                    'created_at' => now(),
                ]);
            } catch (UniqueConstraintViolationException) {
                DB::rollBack();

                return $this->replay($request, $row);
            }

            $response = $next($request);

            // The router turns exceptions into responses, so failures arrive here.
            if ($response->getStatusCode() >= 400) {
                DB::rollBack();

                return $response;
            }
            DB::table(self::TABLE)->where($row)->update([
                'status' => $response->getStatusCode(),
                'body' => $response->getContent(),
            ]);
            DB::commit();

            return $response;
        } catch (\Throwable $e) {
            DB::rollBack();
            throw $e;
        }
    }

    public static function prune(): int
    {
        return DB::table(self::TABLE)->where('created_at', '<', now()->subDays(self::KEEP_DAYS))->delete();
    }

    /**
     * Overwrite fields of saved answers to POST $path whose `data.id` is one of
     * $ids. A deleted chat message must not live on in its write's answer: a
     * resend then gets what the room shows, the tombstone.
     *
     * @param  list<int>  $ids
     * @param  array<string,mixed>  $fields
     */
    public static function rewrite(string $path, array $ids, array $fields): void
    {
        // By the answer's opening text (`{"data":{"id":N,`), not JSON_EXTRACT:
        // MySQL 8 stops with an error on a stored body that is not JSON.
        foreach (array_chunk(array_values(array_unique($ids)), 100) as $chunk) {
            $rows = DB::table(self::TABLE)
                ->where('method', 'POST')->where('path', $path)
                ->where(function ($q) use ($chunk) {
                    foreach ($chunk as $id) {
                        $q->orWhere('body', 'like', '{"data":{"id":'.(int) $id.',%');
                    }
                })
                ->get(['id', 'body']);
            foreach ($rows as $row) {
                $saved = json_decode((string) $row->body, true);
                if (! is_array($saved['data'] ?? null) || ! in_array((int) ($saved['data']['id'] ?? 0), $chunk, true)) {
                    continue;
                }
                $saved['data'] = array_merge($saved['data'], $fields);
                DB::table(self::TABLE)->where('id', $row->id)->update(['body' => json_encode($saved)]);
            }
        }
    }

    /** @param array{user_id:int,key:string} $row */
    private function replay(Request $request, array $row): Response
    {
        $saved = DB::table(self::TABLE)->where($row)->first();
        if ($saved === null || $saved->method !== $request->method() || $saved->path !== $request->path()) {
            return response()->json(['message' => 'معرّف الطلب غير صالح.'], 422);
        }

        return JsonResponse::fromJsonString($saved->body, $saved->status, [self::REPLAYED => 'true']);
    }
}
