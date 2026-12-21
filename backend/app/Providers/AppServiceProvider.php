<?php

namespace App\Providers;

use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        // The app downloads the pictures and recordings once, to have them offline.
        RateLimiter::for('files', fn (Request $request) => Limit::perMinute(240)->by('files:'.($request->user()?->id ?: $request->ip())));
        // المحادثات: a room open polls every second or two, the bell every few seconds.
        RateLimiter::for('chat', fn (Request $request) => Limit::perMinute(300)->by('chat:'.($request->user()?->id ?: $request->ip())));
        RateLimiter::for('api', fn (Request $request) => Limit::perMinute(120)->by($request->user()?->id ?: $request->ip()));
        // Sign-in codes: a few per minute from one address, whatever the number.
        RateLimiter::for('sign-in', fn (Request $request) => Limit::perMinute(10)->by('sign-in:'.$request->ip()));
    }
}
