<?php

declare(strict_types=1);

namespace App\Modules\Waterbody\Application;

/** Public WGS84 cells; rows are 0.01°, column density follows the row's latitude. */
final readonly class DepthTileKey
{
    private function __construct(public string $key, public int $row, public int $column, private int $columns) {}

    public static function parse(string $key): ?self
    {
        if (preg_match('/^(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})$/D', $key, $parts) !== 1) {
            return null;
        }
        $row = (int) $parts[1];
        $column = (int) $parts[2];
        if ($row >= 18000) {
            return null;
        }
        $columns = max(1, (int) round(36000 * cos(deg2rad(($row + 0.5) / 100 - 90))));

        return $column < $columns ? new self($key, $row, $column, $columns) : null;
    }

    /** @return array{float,float,float,float} west, south, east, north */
    public function bounds(): array
    {
        return [$this->column * 360 / $this->columns - 180, $this->row / 100 - 90,
            ($this->column + 1) * 360 / $this->columns - 180, ($this->row + 1) / 100 - 90];
    }
}
