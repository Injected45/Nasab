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
            'national_id' => ['nullable', 'string', 'regex:/^[0-9]{6,20}$/'],
            'stage' => ['integer', 'between:1,5'],
            'mother_id' => ['nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')],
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
            'national_id.regex' => 'الرقم الوطني أرقام فقط.',
            'stage.between' => 'المرحلة من 1 إلى 5.',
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
            // A father is a man and a mother a woman (the app moves a child
            // entered under a woman to mother_id before sending).
            // toBase(): the raw column, not the enum cast.
            $gender = fn ($id) => is_int($id) ? \App\Models\Person::query()->whereKey($id)->toBase()->value('gender') : null;
            if (isset($data['father_id']) && ! $v->errors()->has('father_id') && $gender($data['father_id']) === 'female') {
                $v->errors()->add('father_id', 'الأب يجب أن يكون ذكرًا؛ اختر الأم كوالدة.');
            }
            if (isset($data['mother_id']) && ! $v->errors()->has('mother_id') && $gender($data['mother_id']) === 'male') {
                $v->errors()->add('mother_id', 'الأم يجب أن تكون أنثى.');
            }
        }];
    }
}
