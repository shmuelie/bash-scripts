#!/usr/bin/env bats

setup() {
    REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    export PATH="$REPO_ROOT/bin:$PATH"
}

@test "compare-package-version compares 1 to 6+ segment numeric versions accurately" {
    run compare-package-version '2.56.1.0.1' '2.56.1.0.2'
    [ "$status" -eq 0 ]
    [ "$output" = '-1' ]

    run compare-package-version '2.56.1.0.10' '2.56.1.0.2'
    [ "$status" -eq 0 ]
    [ "$output" = '1' ]

    run compare-package-version '1.2.3.4.5.6' '1.2.3.4.5.6'
    [ "$status" -eq 0 ]
    [ "$output" = '0' ]

    run compare-package-version '10' '2'
    [ "$status" -eq 0 ]
    [ "$output" = '1' ]
}

@test "compare-package-version right-pads shorter versions with zeros and normalizes leading zeros" {
    run compare-package-version '2.56.1' '2.56.1.0.0'
    [ "$status" -eq 0 ]
    [ "$output" = '0' ]

    run compare-package-version '2' '2.0'
    [ "$status" -eq 0 ]
    [ "$output" = '0' ]

    run compare-package-version '2.56.1' '2.56.1.0.1'
    [ "$status" -eq 0 ]
    [ "$output" = '-1' ]

    run compare-package-version '01.002.0003' '1.2.3'
    [ "$status" -eq 0 ]
    [ "$output" = '0' ]

    run compare-package-version '000' '0.0.0'
    [ "$status" -eq 0 ]
    [ "$output" = '0' ]
}

@test "compare-package-version handles arbitrary-precision segments exceeding 64-bit integers" {
    run compare-package-version '1.99999999999999999999999999998' '1.99999999999999999999999999999'
    [ "$status" -eq 0 ]
    [ "$output" = '-1' ]

    run compare-package-version '1.100000000000000000000000000000' '1.99999999999999999999999999999'
    [ "$status" -eq 0 ]
    [ "$output" = '1' ]
}

@test "compare-package-version fails closed on empty, whitespace, signed, malformed, or non-ASCII inputs" {
    local bad
    for bad in '' ' ' ' 1.0' '1.0 ' '.1' '1.' '1..2' '+1.0' '1.-2' '1.2.a' '1.2.3-rc1' 'v1.2.3' '١.٢'; do
        run compare-package-version "$bad" '1.0'
        [ "$status" -ne 0 ]
        [[ "$output" == *"Invalid numeric package version"* ]]
    done

    run compare-package-version -- '-1.0' '1.0'
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid numeric package version"* ]]

    run compare-package-version '1.0' 'bad'
    [ "$status" -ne 0 ]
    [[ "$output" == *"DifferenceVersion"* ]]
}

@test "compare-package-version validates argument count and options" {
    run compare-package-version --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: compare-package-version"* ]]

    run compare-package-version '1.0'
    [ "$status" -ne 0 ]

    run compare-package-version '1.0' '2.0' '3.0'
    [ "$status" -ne 0 ]

    run compare-package-version --unknown '1.0' '2.0'
    [ "$status" -ne 0 ]
}
