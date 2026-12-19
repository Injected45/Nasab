<?php

namespace App\Services;

use App\Models\Event;
use App\Models\Marriage;
use App\Models\Person;
use Illuminate\Support\Facades\DB;

/**
 * Imports a family file in the app's export format
 * ({persons:[{id, firstName, fatherId, marriageId, ...}], marriages:[...]}).
 *
 * The whole file is validated in memory first (links, cycles, values);
 * nothing is written unless all of it is valid. Ids are kept when the
 * tree is empty, otherwise remapped with every link preserved.
 */
class FamilyImporter
{
    private const VERIFICATION = [
        'documented' => 'documented',
        'oralTradition' => 'oral_tradition', 'oral_tradition' => 'oral_tradition',
        'historicalSource' => 'historical_source', 'historical_source' => 'historical_source',
    ];

    private const EVENT_TYPES = [
        'new_birth' => 'new_birth', 'newBirth' => 'new_birth',
        'gathering' => 'gathering',
        'death_notice' => 'death_notice', 'deathNotice' => 'death_notice',
    ];

    private const ORIGIN = [
        'inside' => 'inside', 'داخل العائلة/القبيلة' => 'inside',
        'outside' => 'outside', 'من خارج العائلة/القبيلة' => 'outside',
    ];

    public function __construct(
        private readonly TreeVersion $versions,
        private readonly AuditLogger $audit,
    ) {}

    /**
     * @return array{persons:int, marriages:int, events:int, kept_ids:bool}
     *
     * @throws \InvalidArgumentException with an explanation when the file is invalid
     */
    public function import(array $data): array
    {
        [$persons, $marriages] = $this->validate($data);
        $events = $this->validateEvents($data['events'] ?? []);

        return DB::transaction(function () use ($persons, $marriages, $events) {
            $keep = Person::withTrashed()->doesntExist() && Marriage::withTrashed()->doesntExist();
            $version = $this->versions->bump();
            $personIds = [];
            $marriageIds = [];

            // 1) persons without links, 2) marriages, 3) links.
            foreach ($persons as $p) {
                $row = new Person([
                    'first_name' => $p['first_name'],
                    'nickname' => $p['nickname'],
                    'gender' => $p['gender'],
                    'is_alive' => $p['is_alive'],
                    'birth_year' => $p['birth_year'],
                    'death_year' => $p['death_year'],
                    'birth_place' => $p['birth_place'],
                    'current_place' => $p['current_place'],
                    'burial_place' => $p['burial_place'],
                    'verification' => $p['verification'],
                    'verification_source' => $p['verification_source'],
                    'is_locked' => $p['is_locked'],
                    'bio' => $p['bio'],
                    'phone' => $p['phone'],
                    'national_id' => $p['national_id'],
                    'stage' => $p['stage'],
                ]);
                if ($keep) {
                    $row->id = $p['id'];
                }
                $row->tree_version = $version;
                $row->save();
                $personIds[$p['id']] = $row->id;
            }
            foreach ($marriages as $m) {
                $row = new Marriage([
                    'husband_id' => $personIds[$m['husband_id']],
                    'wife_id' => $m['wife_id'] === null ? null : $personIds[$m['wife_id']],
                    'wife_name' => $m['wife_name'],
                    'wife_info' => $m['wife_info'],
                    'origin_type' => $m['origin_type'],
                    'order' => $m['order'],
                ]);
                if ($keep) {
                    $row->id = $m['id'];
                }
                $row->tree_version = $version;
                $row->save();
                $marriageIds[$m['id']] = $row->id;
            }
            foreach ($persons as $p) {
                if ($p['father_id'] === null && $p['mother_id'] === null && $p['marriage_id'] === null) {
                    continue;
                }
                Person::query()->whereKey($personIds[$p['id']])->update([
                    'father_id' => $p['father_id'] === null ? null : $personIds[$p['father_id']],
                    'mother_id' => $p['mother_id'] === null ? null : $personIds[$p['mother_id']],
                    'marriage_id' => $p['marriage_id'] === null ? null : $marriageIds[$p['marriage_id']],
                ]);
            }

            foreach ($events as $e) {
                Event::query()->create($e);
            }

            $result = ['persons' => count($persons), 'marriages' => count($marriages), 'events' => count($events), 'kept_ids' => $keep];
            $this->audit->log(null, 'tree.imported', 'tree', null, null, $result);

            return $result;
        });
    }

    /** @return array{0: list<array>, 1: list<array>} normalized persons and marriages */
    private function validate(array $data): array
    {
        $rawPersons = $data['persons'] ?? null;
        $rawMarriages = $data['marriages'] ?? [];
        if (! is_array($rawPersons) || $rawPersons === [] || ! is_array($rawMarriages)) {
            throw new \InvalidArgumentException('File must contain a non-empty "persons" list.');
        }

        $persons = [];
        foreach ($rawPersons as $i => $p) {
            $id = $p['id'] ?? null;
            $name = trim((string) ($p['firstName'] ?? ''));
            if (! is_int($id)) {
                throw new \InvalidArgumentException("persons[$i]: missing integer id.");
            }
            if ($name === '' || mb_strlen($name) > 80) {
                throw new \InvalidArgumentException("person $id: firstName is empty or longer than 80 characters.");
            }
            if (isset($persons[$id])) {
                throw new \InvalidArgumentException("person $id: duplicate id.");
            }
            $verification = self::VERIFICATION[$p['verification'] ?? 'documented'] ?? null;
            if ($verification === null) {
                throw new \InvalidArgumentException("person $id: unknown verification \"{$p['verification']}\".");
            }
            $gender = $p['gender'] ?? 'male';
            if (! in_array($gender, ['male', 'female'], true)) {
                throw new \InvalidArgumentException("person $id: unknown gender \"$gender\".");
            }
            $persons[$id] = [
                'id' => $id,
                'first_name' => $name,
                'nickname' => self::text($p['nickname'] ?? null),
                'gender' => $gender,
                'is_alive' => (bool) ($p['isAlive'] ?? true),
                'father_id' => $p['fatherId'] ?? null,
                'mother_id' => $p['motherId'] ?? null,
                'marriage_id' => $p['marriageId'] ?? null,
                'birth_year' => $p['birthYear'] ?? null,
                'death_year' => $p['deathYear'] ?? null,
                'birth_place' => self::text($p['birthPlace'] ?? null),
                'current_place' => self::text($p['currentPlace'] ?? null),
                'burial_place' => self::text($p['burialPlace'] ?? null),
                'verification' => $verification,
                'verification_source' => self::text($p['verificationSource'] ?? null),
                'is_locked' => (bool) ($p['isLocked'] ?? false),
                'bio' => self::text($p['bio'] ?? null),
                'phone' => self::text($p['phone'] ?? null),
                'national_id' => self::text($p['nationalId'] ?? null),
                'stage' => isset($p['stage']) ? (int) $p['stage'] : null,
            ];
        }

        $marriages = [];
        foreach ($rawMarriages as $i => $m) {
            $id = $m['id'] ?? null;
            if (! is_int($id) || isset($marriages[$id])) {
                throw new \InvalidArgumentException("marriages[$i]: missing or duplicate id.");
            }
            if (! isset($persons[$m['husbandId'] ?? null])) {
                throw new \InvalidArgumentException("marriage $id: husband {$m['husbandId']} is not in the file.");
            }
            $origin = self::ORIGIN[$m['originType'] ?? 'inside'] ?? null;
            if ($origin === null) {
                throw new \InvalidArgumentException("marriage $id: unknown originType \"{$m['originType']}\".");
            }
            $wifeId = $m['wifeId'] ?? null;
            if ($wifeId !== null && ! isset($persons[$wifeId])) {
                throw new \InvalidArgumentException("marriage $id: wife $wifeId is not in the file.");
            }
            $marriages[$id] = [
                'id' => $id,
                'husband_id' => $m['husbandId'],
                'wife_id' => $wifeId,
                'wife_name' => trim((string) ($m['wifeName'] ?? '')) ?: '—',
                'wife_info' => self::text($m['wifeInfo'] ?? null),
                'origin_type' => $origin,
                'order' => (int) ($m['order'] ?? 1),
            ];
        }

        foreach ($persons as $id => $p) {
            if ($p['father_id'] !== null && ! isset($persons[$p['father_id']])) {
                throw new \InvalidArgumentException("person $id: father {$p['father_id']} is not in the file.");
            }
            if ($p['mother_id'] !== null && ! isset($persons[$p['mother_id']])) {
                throw new \InvalidArgumentException("person $id: mother {$p['mother_id']} is not in the file.");
            }
            if ($p['marriage_id'] !== null) {
                $m = $marriages[$p['marriage_id']] ?? null;
                if ($m === null) {
                    throw new \InvalidArgumentException("person $id: marriage {$p['marriage_id']} is not in the file.");
                }
                if ($m['husband_id'] !== $p['father_id']) {
                    throw new \InvalidArgumentException("person $id: marriage {$p['marriage_id']} belongs to another father.");
                }
            }
        }
        foreach ($persons as $id => $p) {
            $seen = [];
            for ($cur = $id; $cur !== null; $cur = $persons[$cur]['father_id']) {
                if (isset($seen[$cur])) {
                    throw new \InvalidArgumentException("person $id: father chain loops back to $cur.");
                }
                $seen[$cur] = true;
            }
        }

        return [array_values($persons), array_values($marriages)];
    }

    /** @return list<array{type:string,title:string,details:?string,event_date:?string}> */
    private function validateEvents(mixed $raw): array
    {
        if (! is_array($raw)) {
            throw new \InvalidArgumentException('"events" must be a list.');
        }
        $out = [];
        foreach ($raw as $i => $e) {
            $type = self::EVENT_TYPES[$e['type'] ?? ''] ?? null;
            $title = trim((string) ($e['title'] ?? ''));
            if ($type === null || $title === '') {
                throw new \InvalidArgumentException("events[$i]: unknown type or empty title.");
            }
            $date = $e['eventDate'] ?? $e['event_date'] ?? null;
            $out[] = [
                'type' => $type,
                'title' => $title,
                'details' => self::text($e['details'] ?? null),
                // Older app exports carried display text such as «اليوم»; keep real dates only.
                'event_date' => is_string($date) && preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) ? $date : null,
            ];
        }

        return $out;
    }

    private static function text(mixed $v): ?string
    {
        if (! is_string($v)) {
            return null;
        }
        $v = trim($v);

        return $v === '' ? null : $v;
    }
}
