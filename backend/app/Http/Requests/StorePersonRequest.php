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
        // A child needs a parent (father, or mother alone); only the super
        // admin may add a person with none (the first ancestor of a line).
        $rules['father_id'] = [
            Rule::requiredIf(fn () => ! $this->filled('mother_id') && ! $this->user()?->isSuperAdmin()),
            'nullable', 'integer', Rule::exists('persons', 'id')->whereNull('deleted_at'),
        ];

        return $rules;
    }
}
