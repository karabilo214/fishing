<?php

declare(strict_types=1);

namespace App\Shared\Contracts\Ai;

enum AiContractDirection: string
{
    case Input = 'input';
    case Output = 'output';
}
