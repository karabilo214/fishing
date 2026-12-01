<?php

declare(strict_types=1);

namespace App\Modules\Recommendation\Infrastructure\Console;

use App\Modules\Recommendation\Application\DailyFactCollector;
use App\Shared\Contracts\Recommendation\DailyFactsRequest;
use App\Shared\Exceptions\ApiException;
use Carbon\CarbonImmutable;
use DateInvalidTimeZoneException;
use Illuminate\Console\Command;
use InvalidArgumentException;
use Throwable;

/** Local diagnostic entry point; personal context is never logged or sent to an AI. */
final class DailyFactsCommand extends Command
{
    protected $signature = 'recommendations:facts {waterbody : Waterbody UUID} {date : Local YYYY-MM-DD} {--timezone= : Explicit IANA timezone} {--user= : Optional profile owner UUID (trusted local operator)}';

    protected $description = 'Collect sourced daily recommendation facts without an AI call';

    public function handle(DailyFactCollector $collector): int
    {
        try {
            $timezone = $this->option('timezone');
            if (! is_string($timezone) || $timezone === '') {
                throw new InvalidArgumentException('Explicit timezone required.');
            }
            $user = $this->option('user');
            $request = new DailyFactsRequest(
                $this->argument('waterbody'),
                $this->argument('date'),
                $timezone,
                CarbonImmutable::now()->toDateTimeImmutable(),
                is_string($user) && $user !== '' ? $user : null,
            );
            $this->output->writeln(json_encode($collector->collect($request), JSON_THROW_ON_ERROR | JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES));

            return self::SUCCESS;
        } catch (InvalidArgumentException|DateInvalidTimeZoneException $error) {
            $this->components->error('Invalid facts request.');
        } catch (ApiException $error) {
            $this->components->error($error->errorCode);
        } catch (Throwable $error) {
            logger()->error('Daily fact collection failed.', ['exception_class' => $error::class]);
            $this->components->error('Fact collection failed.');
        }

        return self::FAILURE;
    }
}
