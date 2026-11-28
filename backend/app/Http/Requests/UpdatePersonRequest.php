<?php

namespace App\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class UpdatePersonRequest extends FormRequest
{
    use PersonRules;

    public function rules(): array
    {
        $rules = array_map(fn ($r) => ['sometimes', ...$r], $this->fieldRules());
        $rules['first_name'] = ['sometimes', 'required', 'string', 'max:80'];
        $rules['father_id'] = ['sometimes', 'nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')];
        $rules['mother_id'] = ['sometimes', 'nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at')];
        $rules['version'] = ['required', 'integer', 'min:1'];

        return $rules;
    }

    /** Validated fields to change, without the optimistic-lock version. */
    public function changes(): array
    {
        return collect($this->validated())->except('version')->all();
    }
}
