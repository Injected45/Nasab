<?php

namespace App\Http\Requests;

use App\Enums\Gender;
use App\Enums\Verification;
use Illuminate\Validation\Rule;
use Illuminate\Validation\Validator;

/** Field rules and Arabic messages shared by person create/update. */
trait PersonRules
{
    protected function fieldRules(): array
    {
        $year = ['nullable', 'integer', 'min:-5000', 'max:'.now()->year];

        return [
            'first_name' => ['string', 'max:80'],
            'nickname' => ['nullable', 'string', 'max:120'],
            'gender' => [Rule::enum(Gender::class)],
            'is_alive' => ['boolean'],
            'marriage_id' => ['nullable', 'integer', Rule::exists('marriages', 'id')->whereNull('deleted_at')],
            'birth_year' => $year,
            'death_year' => $year,
            'birth_place' => ['nullable', 'string', 'max:120'],
            'current_place' => ['nullable', 'string', 'max:120'],
            'burial_place' => ['nullable', 'string', 'max:120'],
            'verification' => [Rule::enum(Verification::class)],
            'verification_source' => ['nullable', 'string', 'max:255'],
            'bio' => ['nullable', 'string', 'max:2000'],
            'phone' => ['nullable', 'string', 'regex:/^\+?[0-9\-]{7,20}$/'],
            'is_locked' => $this->user()?->isSuperAdmin() ? ['boolean'] : ['prohibited'],
        ];
    }

    public function messages(): array
    {
        return [
            'first_name.required' => 'يرجى إدخال الاسم الأول.',
            'father_id.required' => 'يرجى اختيار الأب في السلسلة.',
            'father_id.exists' => 'يرجى اختيار الأب في السلسلة.',
            'birth_year.max' => 'السنة في المستقبل',
            'death_year.max' => 'السنة في المستقبل',
            'birth_year.integer' => 'أدخل سنة صحيحة (أرقام فقط)',
            'death_year.integer' => 'أدخل سنة صحيحة (أرقام فقط)',
            'phone.regex' => 'رقم الهاتف غير صالح.',
            'is_locked.prohibited' => 'قفل السجلات متاح للإدارة العليا فقط.',
        ];
    }

    /** Whitespace-only names count as missing. */
    protected function prepareForValidation(): void
    {
        if (is_string($this->input('first_name'))) {
            $this->merge(['first_name' => trim($this->input('first_name'))]);
        }
    }

    public function after(): array
    {
        return [function (Validator $v) {
            $data = $this->all();
            $birth = $data['birth_year'] ?? null;
            $death = $data['death_year'] ?? null;
            if (is_int($birth) && is_int($death) && $death < $birth && ! $v->errors()->has('death_year')) {
                $v->errors()->add('death_year', 'سنة الوفاة قبل سنة الميلاد.');
            }
        }];
    }
}
