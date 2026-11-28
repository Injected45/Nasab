<?php

use App\Models\User;

it('limits each user to 120 API requests per minute', function () {
    $u = User::factory()->member()->create();
    $this->actingAs($u, 'sanctum');
    foreach (range(1, 120) as $_) {
        $this->getJson('/api/v1/me')->assertOk();
    }
    $this->getJson('/api/v1/me')->assertStatus(429)->assertJsonPath('message', 'محاولات كثيرة، حاول لاحقاً.');
});
