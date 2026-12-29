package Fake::DyingImport;

# An import of its own that dies, so its defaults cannot be known.

use strict;
use warnings FATAL => 'all';

use 5.014;

sub import { die "no import for you\n" }

1;
