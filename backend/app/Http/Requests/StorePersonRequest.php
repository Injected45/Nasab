<?php

namespace App\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class StorePersonRequest extends FormRequest
{
    use PersonRules;

    public function rules(): array
    {
        $rules = $this->fieldRules();
        $rules['first_name'] = ['required', ...$rules['first_name']];
        $rules['father_id'] = ['required', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')];

        return $rules;
    }
}
