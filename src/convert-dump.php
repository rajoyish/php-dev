<?php

declare(strict_types=1);

// Make a mysqldump or mariadb-dump file load into the other kind of server.
// Rows of data are left alone; only DDL and version comments change.
// The macOS counterpart of Convert-DeDump in windows/mysql.ps1.
//
// Usage: php convert-dump.php <in> <out> <mariadb|mysql>

function convert_dump_line(string $line, string $to): ?string
{
    if (str_starts_with($line, 'INSERT INTO ')) {
        return $line;
    }

    if ($to === 'mariadb') {
        // MySQL 8+ collations MariaDB 10.x doesn't have
        if (str_contains($line, '0900')) {
            $line = str_replace('utf8mb4_0900_bin', 'utf8mb4_bin', $line);
            $line = preg_replace('/utf8mb4_(?:[a-z]+_)*0900_[a-z_]+/', 'utf8mb4_unicode_ci', $line);
        }
        // /*!80016 ... */ is MySQL-only syntax, but MariaDB (10xxxx) runs it because 80016 < its version.
        if (str_contains($line, '/*!')) {
            $line = preg_replace('~/\*![89]\d{4}\s[^*]*(?:\*(?!/)[^*]*)*\*/ ?~', '', $line);
        }
    } else {
        // mariadb-dump's sandbox line stops the mysql client.
        if (str_starts_with($line, '/*M!999999')) {
            return null;
        }
        // /*!100616 ... */ means MariaDB 10.6.16+; MySQL reads five digits and runs the rest.
        if (str_contains($line, '/*!')) {
            $line = preg_replace('~/\*!\d{6}\s[^*]*(?:\*(?!/)[^*]*)*\*/ ?~', '', $line);
        }
    }

    return trim($line) === ';' ? null : $line;
}

if (realpath($_SERVER['SCRIPT_FILENAME'] ?? '') !== __FILE__) {
    return;
}

[, $in, $out, $to] = $argv + [null, null, null, null];

if (!in_array($to, ['mariadb', 'mysql'], true) || !is_file((string) $in)) {
    fwrite(STDERR, "usage: php convert-dump.php <in> <out> <mariadb|mysql>\n");
    exit(2);
}

$reader = fopen($in, 'rb');
$writer = fopen($out, 'wb');

if ($reader === false || $writer === false) {
    fwrite(STDERR, "convert-dump: can't open $in or $out\n");
    exit(1);
}

while (($line = fgets($reader)) !== false) {
    $converted = convert_dump_line(rtrim($line, "\r\n"), $to);

    if ($converted !== null) {
        fwrite($writer, $converted . "\n");
    }
}

fclose($reader);
exit(fclose($writer) ? 0 : 1);
