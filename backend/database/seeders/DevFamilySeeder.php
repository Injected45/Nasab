<?php

namespace Database\Seeders;

use App\Models\Event;
use App\Models\Marriage;
use App\Models\Person;
use App\Models\Setting;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;

/**
 * The prototype family from nasab_app/lib/data/seed_data.dart, with the
 * same ids so server and app tests share expectations.
 */
class DevFamilySeeder extends Seeder
{
    public const PERSONS = [
        ['id' => 1, 'first_name' => 'آدم', 'nickname' => 'أبو البشر عليه السلام', 'is_alive' => false, 'father_id' => null, 'marriage_id' => null, 'birth_year' => null, 'death_year' => null, 'birth_place' => 'الجنة ثم الأرض', 'current_place' => 'الأصل التاريخي', 'burial_place' => 'مروي تاريخياً', 'verification' => 'historical_source', 'verification_source' => 'النصوص الشرعية والتاريخية', 'is_locked' => true, 'bio' => 'الجذر الأعلى لسلسلة النسب البشري كما تم اعتماده في هيكلة التطبيق.', 'phone' => null, 'narration_title' => 'مقدمة في حفظ عمود النسب'],
        ['id' => 2, 'first_name' => 'عدنان', 'nickname' => 'جد العرب العدنانية', 'is_alive' => false, 'father_id' => 1, 'marriage_id' => null, 'birth_year' => -120, 'death_year' => -50, 'birth_place' => 'الحجاز', 'current_place' => 'مكة المكرمة', 'burial_place' => 'الحجاز', 'verification' => 'historical_source', 'verification_source' => 'كتب الأنساب العربية', 'is_locked' => true, 'bio' => 'حلقة وصل تاريخية مرجعية في كتب الأنساب.', 'phone' => null, 'narration_title' => 'تسلسل الأصول الكبرى'],
        ['id' => 3, 'first_name' => 'برعاص', 'nickname' => 'الجد الجامع للفرع', 'is_alive' => false, 'father_id' => 2, 'marriage_id' => null, 'birth_year' => 1450, 'death_year' => 1520, 'birth_place' => 'الجبل الأخضر', 'current_place' => 'البيضاء وضواحيها', 'burial_place' => 'الجبل الأخضر', 'verification' => 'oral_tradition', 'verification_source' => 'الموروث العائلي والروايات المتواترة', 'is_locked' => true, 'bio' => 'الأصل المحوري الذي تتفرع منه البطون والفروع في التطبيق.', 'phone' => null, 'narration_title' => 'مروية الجدود حول موطن برعاص'],
        ['id' => 4, 'first_name' => 'سالم', 'nickname' => 'أبو سالم', 'is_alive' => false, 'father_id' => 3, 'marriage_id' => 101, 'birth_year' => 1865, 'death_year' => 1938, 'birth_place' => 'البيضاء', 'current_place' => 'البيضاء', 'burial_place' => 'مقبرة البيضاء القديمة', 'verification' => 'documented', 'verification_source' => 'وثائق عائلية محفوظة', 'is_locked' => true, 'bio' => 'مؤسس البطن الأول؛ عُرف بالحكمة وحفظ صلة الرحم.', 'phone' => null, 'narration_title' => 'كلمة الذاكرة عن الجد سالم'],
        ['id' => 5, 'first_name' => 'مختار', 'nickname' => 'شيخ الفرع', 'is_alive' => false, 'father_id' => 3, 'marriage_id' => 102, 'birth_year' => 1872, 'death_year' => 1945, 'birth_place' => 'شحات', 'current_place' => 'بنغازي', 'burial_place' => 'بنغازي', 'verification' => 'documented', 'verification_source' => 'سجلات عائلية ومرويات موثقة', 'is_locked' => true, 'bio' => 'مؤسس البطن الثاني؛ انتقل جزء من ذريته إلى بنغازي وطرابلس.', 'phone' => null, 'narration_title' => 'رحلة الانتقال إلى بنغازي'],
        ['id' => 6, 'first_name' => 'عبدالله', 'nickname' => 'أبو المهدي', 'is_alive' => true, 'father_id' => 4, 'marriage_id' => 101, 'birth_year' => 1958, 'death_year' => null, 'birth_place' => 'البيضاء', 'current_place' => 'البيضاء', 'burial_place' => null, 'verification' => 'documented', 'verification_source' => 'معرفة مباشرة ووثائق رسمية', 'is_locked' => false, 'bio' => 'من أبناء البطن الأول، مهتم بحفظ تاريخ العائلة.', 'phone' => '+218-91-0000001', 'narration_title' => 'وصية للأبناء والأحفاد'],
        ['id' => 7, 'first_name' => 'المهدي', 'nickname' => 'المشرف العام', 'is_alive' => true, 'father_id' => 6, 'marriage_id' => 103, 'birth_year' => 1988, 'death_year' => null, 'birth_place' => 'البيضاء', 'current_place' => 'البيضاء', 'burial_place' => null, 'verification' => 'documented', 'verification_source' => 'سجل مباشر', 'is_locked' => false, 'bio' => 'متابع لتطوير وتنظيم شجرة نسب برعاص.', 'phone' => '+218-92-0000002', 'narration_title' => 'رؤية حفظ الشجرة للأجيال القادمة'],
        ['id' => 8, 'first_name' => 'إبراهيم', 'nickname' => 'أبو خالد', 'is_alive' => true, 'father_id' => 5, 'marriage_id' => 102, 'birth_year' => 1962, 'death_year' => null, 'birth_place' => 'بنغازي', 'current_place' => 'طرابلس', 'burial_place' => null, 'verification' => 'documented', 'verification_source' => 'معرفة مباشرة', 'is_locked' => false, 'bio' => 'من فرع البطن الثاني المقيمين في طرابلس.', 'phone' => '+218-94-0000003', 'narration_title' => 'ذكريات الجمعات العائلية'],
        ['id' => 9, 'first_name' => 'خالد', 'nickname' => 'بن إبراهيم', 'is_alive' => true, 'father_id' => 8, 'marriage_id' => 104, 'birth_year' => 1992, 'death_year' => null, 'birth_place' => 'طرابلس', 'current_place' => 'طرابلس', 'burial_place' => null, 'verification' => 'documented', 'verification_source' => 'سجل مباشر', 'is_locked' => false, 'bio' => 'عضو نشط في توثيق فرع طرابلس.', 'phone' => '+218-91-0000004', 'narration_title' => null],
        ['id' => 10, 'first_name' => 'سالم (مكرر للفحص)', 'nickname' => 'نسخة قيد الدمج', 'is_alive' => false, 'father_id' => 3, 'marriage_id' => 101, 'birth_year' => 1865, 'death_year' => 1938, 'birth_place' => 'البيضاء', 'current_place' => 'البيضاء', 'burial_place' => 'البيضاء', 'verification' => 'oral_tradition', 'verification_source' => 'إدخال مكرر تجريبي', 'is_locked' => false, 'bio' => 'سجل تجريبي لإظهار أداة دمج التكرارات دون فقدان البيانات.', 'phone' => null, 'narration_title' => null],
    ];

    public const MARRIAGES = [
        ['id' => 101, 'husband_id' => 3, 'wife_name' => 'البطن الأول — أم سالم', 'origin_type' => 'inside', 'order' => 1],
        ['id' => 102, 'husband_id' => 3, 'wife_name' => 'البطن الثاني — أم مختار', 'origin_type' => 'outside', 'order' => 2],
        ['id' => 103, 'husband_id' => 6, 'wife_name' => 'أسرة الكريمة (مصاهرة)', 'origin_type' => 'outside', 'order' => 1],
        ['id' => 104, 'husband_id' => 8, 'wife_name' => 'أسرة طرابلس (مصاهرة)', 'origin_type' => 'outside', 'order' => 1],
    ];

    public function run(): void
    {
        DB::transaction(function () {
            // Persons and marriages reference each other: insert persons
            // without marriage links, then marriages, then link.
            foreach (self::PERSONS as $p) {
                // Narration titles without uploaded audio are not real narrations.
                $row = collect($p)->except(['marriage_id', 'narration_title'])->all();
                Person::query()->create($row);
            }
            foreach (self::MARRIAGES as $m) {
                Marriage::query()->create($m);
            }
            foreach (self::PERSONS as $p) {
                if ($p['marriage_id'] !== null) {
                    Person::query()->whereKey($p['id'])->update(['marriage_id' => $p['marriage_id']]);
                }
            }

            Event::query()->create(['type' => 'new_birth', 'title' => 'رزق الله الأسرة بمولود جديد', 'details' => 'تمت إضافة المولود وربطه بفرعه بعد الاعتماد المركزي.', 'event_date' => now()->toDateString()]);
            Event::query()->create(['type' => 'gathering', 'title' => 'لقاء صلة الرحم السنوي', 'details' => 'دعوة لأبناء الفروع للتعارف وتحديث المرويات التاريخية.', 'event_date' => now()->startOfMonth()->toDateString()]);
            Event::query()->create(['type' => 'death_notice', 'title' => 'إنا لله وإنا إليه راجعون', 'details' => 'نعي فقيد العائلة والدعاء له بالرحمة والمغفرة.', 'event_date' => null]);

            Setting::put('hide_sensitive_for_members', true);
            Setting::put('tree_version', 1);
        });
    }
}
