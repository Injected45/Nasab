<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Services\OfflinePack;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** GET /offline — what the app keeps on the device besides the tree. */
class OfflineController extends Controller
{
    public function __invoke(Request $request, OfflinePack $pack): JsonResponse
    {
        $known = $request->validate([
            'known' => ['sometimes', 'array'],
            'known.*' => ['string', 'max:64'],
        ])['known'] ?? [];

        return response()->json(['sections' => $pack->for($request, $known)]);
    }
}
