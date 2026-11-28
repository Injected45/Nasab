<?php

namespace Tests;

use App\Support\SensitiveFields;
use Illuminate\Foundation\Testing\TestCase as BaseTestCase;

abstract class TestCase extends BaseTestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        // Static per-request memo; the test process outlives a request.
        SensitiveFields::flush();
    }
}
