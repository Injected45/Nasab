<?php

namespace App\Support;

/** Outcome of a permission check: refused, applied directly, or queued for review. */
final class EditDecision
{
    private function __construct(
        public readonly bool $ok,
        public readonly bool $direct,
        public readonly ?string $reason,
    ) {}

    public static function direct(): self
    {
        return new self(true, true, null);
    }

    public static function queued(): self
    {
        return new self(true, false, null);
    }

    public static function deny(string $reason): self
    {
        return new self(false, false, $reason);
    }
}
