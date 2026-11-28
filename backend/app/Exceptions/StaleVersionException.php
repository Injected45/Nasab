<?php

namespace App\Exceptions;

use Illuminate\Http\JsonResponse;
use RuntimeException;

/** Optimistic-lock conflict (Design Decision D7). */
class StaleVersionException extends RuntimeException
{
    public function render(): JsonResponse
    {
        return response()->json(['message' => 'تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة.'], 409);
    }
}
