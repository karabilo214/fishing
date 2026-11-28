<?php

declare(strict_types=1);

namespace App\Modules\User\Domain;

/**
 * Short public identifier used to find friends (spec §19, decision of 28.11.2026), shown as "#K7Q2M".
 *
 * Alphabet without look-alike characters (0/O, 1/I/L) so it can be read out and typed reliably:
 * 31^6 ≈ 887 million combinations. Uniqueness is enforced by the database.
 */
final class PublicId
{
    public const string ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

    public const int LENGTH = 6;

    public static function generate(): string
    {
        $id = '';
        $max = strlen(self::ALPHABET) - 1;

        for ($i = 0; $i < self::LENGTH; $i++) {
            $id .= self::ALPHABET[random_int(0, $max)];
        }

        return $id;
    }

    /**
     * Accepts user input like "#k7q2m" or " K7Q2M " and returns the canonical form, or null if malformed.
     */
    public static function normalise(string $input): ?string
    {
        $id = strtoupper(ltrim(trim($input), '#'));

        return preg_match('/^[' . self::ALPHABET . ']{' . self::LENGTH . '}$/', $id) === 1 ? $id : null;
    }
}
