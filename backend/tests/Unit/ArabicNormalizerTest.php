<?php

use App\Support\ArabicNormalizer;

it('unifies alef variants', function () {
    expect(ArabicNormalizer::normalize('إبراهيم'))->toBe(ArabicNormalizer::normalize('ابراهيم'))
        ->and(ArabicNormalizer::normalize('آدم'))->toBe('ادم')
        ->and(ArabicNormalizer::normalize('أحمد'))->toBe('احمد');
});

it('maps taa marbuta and alef maqsura', function () {
    expect(ArabicNormalizer::normalize('فاطمة'))->toBe('فاطمه')
        ->and(ArabicNormalizer::normalize('مصطفى'))->toBe('مصطفي');
});

it('strips tashkeel and tatweel', function () {
    expect(ArabicNormalizer::normalize('مُخْتَار'))->toBe('مختار')
        ->and(ArabicNormalizer::normalize('مـــختار'))->toBe('مختار');
});

it('trims and collapses whitespace', function () {
    expect(ArabicNormalizer::normalize("  عبد   الله \n"))->toBe('عبد الله');
});
