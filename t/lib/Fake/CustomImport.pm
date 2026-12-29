package Fake::CustomImport;

# An import of its own and no @EXPORT, as Sub::Exporter and Moose make them.

use strict;
use warnings FATAL => 'all';

use 5.014;

sub import {
    my $caller = caller;
    no strict 'refs';
    *{"${caller}::custom_default"} = sub { return 1 };
    return;
}

1;
