<?php

namespace App\Services;

use App\Support\Phone;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Sends a text from the company's WhatsApp number through the gateway the
 * Rehala agent app uses (config services.whatsapp). Aborts with a message
 * for the user when it cannot.
 */
class WhatsApp
{
    public function send(string $phone, string $text): void
    {
        $config = config('services.whatsapp');
        abort_unless($config['url'] && $config['token'] && $config['session'], 503, 'خدمة واتساب غير مهيأة على الخادم. تواصل مع إدارة التطبيق.');
        $url = rtrim($config['url'], '/').'/api/sessions/'.rawurlencode($config['session']);
        $http = fn () => Http::withHeaders(['X-API-Key' => $config['token']])->acceptJson()->connectTimeout(5)->timeout(15);
        $number = Phone::whatsapp($phone);
        try {
            $check = $http()->get("$url/contacts/check/$number");
            abort_if($check->successful() && $check->json('exists') === false, 422, 'هذا الرقم غير مسجل على واتساب.');
            $sent = $http()->post("$url/messages/send-text", ['chatId' => "$number@c.us", 'text' => $text]);
            if ($sent->successful()) {
                return;
            }
            // The gateway can echo the message, so its body stays out of the log.
            Log::error('WhatsApp gateway refused a message', ['status' => $sent->status()]);
        } catch (ConnectionException $e) {
            Log::error('WhatsApp gateway unreachable', ['error' => preg_replace('/\d{6,}/', '***', $e->getMessage())]);
        }
        abort(503, 'تعذر إرسال الرمز عبر واتساب. حاول بعد قليل.');
    }
}
