use strict;
use warnings FATAL => 'all';

use re '/aa';

use 5.014;

use Test::More;

# t/lib has the fake modules that the policy loads, such as Fake::CustomImport.
use FindBin::libs;

use Perl::Critic;
use Perl::Critic::Document;

# -profile => q{} because Perl::Critic otherwise walks up from cwd looking for
# a .perlcriticrc, finds this dist's own, and runs every policy in it against
# these snippets -- which then fail for want of POD rather than for imports.
# Note the hyphen in -single-policy: -single_policy is accepted and silently
# ignored, leaving all 200-odd policies switched on.
# -allow-unsafe because reading @EXPORT means loading the module.
my $critic = Perl::Critic->new(
    -profile         => q{},
    '-single-policy' => 'ProhibitUnusedImports',
    -severity        => 1,
    '-allow-unsafe'  => 1,
);

sub violations {
    my ($source) = @_;
    return scalar $critic->critique( \$source );
}

my %prohibited = (
    'empty parens, name never used'     => qq{use FindBin();\nprint "hi";\n},
    'named import never called'         => qq{use List::Util qw{first};\nmy \$x = 1;\n},
    'hidden behind a sibling use'       => qq{use FindBin();\nuse FindBin::libs;\nmy \$x = 1;\n},
    'several, none called'              => qq{use List::Util qw{first any};\nmy \$x = 1;\n},
    'default import never used'         => qq{use File::Basename;\nmy \$x = 1;\n},
    'only an option, defaults unused'   => qq{use English qw{-no_match_vars};\nmy \$x = 1;\n},
    'an option and a name, name unused' => qq{use English qw{-no_match_vars \$PROCESS_ID};\nmy \$x = \$BASETIME;\n},
    'a string in parens, never called'  => qq{use List::Util ('max');\nmy \$x = 1;\n},
    'quoted words in parens, unused'    => qq{use List::Util (qw(max));\nmy \$x = 1;\n},
    'only a require of the module'      => qq{use File::Temp ();\nrequire File::Temp;\nmy \$x = 1;\n},
    'called in an s/// without /e'      => qq{use List::Util qw{max};\n(my \$s = 'a') =~ s/a/max(1)/;\n},
    'custom import, default unused'     => qq{use Fake::CustomImport;\nmy \$x = 1;\n},
    'named only in its own use'         => qq{use List::Util qw{max}, max => 1;\nmy \$x = 1;\n},
);

foreach my $case ( sort keys %prohibited ) {
    is( violations( $prohibited{$case} ), 1, "$case is a violation" );
}

my %allowed = (
    'package variable used'           => qq{use FindBin();\nprint \$FindBin::Bin;\n},
    'used inside a string'            => qq{use FindBin();\nmy \$p = "\$FindBin::Bin/../lib";\n},
    'used inside a heredoc'           => qq{use FindBin();\nmy \$p = <<"END";\n\$FindBin::Bin\nEND\n},
    'fully qualified call'            => qq{use POSIX();\nPOSIX::floor(1.5);\n},
    'class method call'               => qq{use Trog::Thing();\nTrog::Thing->new();\n},
    'named import called'             => qq{use List::Util qw{any};\nany { \$_ } \@x;\n},
    'one of several used'             => qq{use List::Util qw{first any};\nany { \$_ } \@x;\n},
    'default import used'             => qq{use File::Basename;\nbasename('/a/b');\n},
    'a pragma'                        => qq{use strict;\nmy \$x = 1;\n},
    'warnings'                        => qq{use warnings;\nmy \$x = 1;\n},
    'FindBin::libs'                   => qq{use FindBin::libs;\nmy \$x = 1;\n},
    'Test::NoWarnings'                => qq{use Test::NoWarnings;\nmy \$x = 1;\n},
    'Test2 NoWarnings'                => qq{use Test2::Plugin::NoWarnings;\nmy \$x = 1;\n},
    'Mojo::Base flags'                => qq{use Mojo::Base -base, -signatures;\nmy \$x = 1;\n},
    'a version check'                 => qq{use 5.014;\nmy \$x = 1;\n},
    'parent'                          => qq{use parent qw{Some::Base};\nmy \$x = 1;\n},
    'constant'                        => qq{use constant PI => 3;\nmy \$x = 1;\n},
    'import tag'                      => qq{use POSIX qw{:sys_wait_h};\nWNOHANG();\n},
    'only an option, a default used'  => qq{use English qw{-no_match_vars};\nmy \$x = \$PROCESS_ID;\n},
    'an option and a name, name used' => qq{use English qw{-no_match_vars \$PROCESS_ID};\nmy \$x = \$PROCESS_ID;\n},
    'ampersand call'                  => qq{use List::Util qw{first};\n\&first;\n},
    'import from Exporter'            => qq{use Exporter qw{import};\nour \@EXPORT_OK = qw{f};\n},
    'unimport as well'                => qq{use Exporter qw{import unimport};\nmy \$x = 1;\n},
    'a string in parens, called'      => qq{use List::Util ('max');\nmax(1);\n},
    'quoted words in parens, called'  => qq{use List::Util (qw(max));\nmax(1);\n},
    'class call after a require'      => qq{use File::Temp ();\nrequire File::Temp;\nFile::Temp->new;\n},
    'called in an s///e replacement'  => qq{use List::Util qw{max};\n(my \$s = 'a') =~ s/a/max(1,2)/e;\n},
    'called in \@{[ ]} in a string'   => qq{use List::Util qw{max};\nprint "\@{[ max(1,2) ]}";\n},
    'called in \${\\ } in a string'   => qq{use List::Util qw{max};\nprint "\${\\ max(1,2) }";\n},
    'called in a string in an s///e'  => qq{use List::Util qw{max};\n(my \$s = 'a') =~ s/a/"\@{[ max(1) ]}"/e;\n},
    'custom import, default called'   => qq{use Fake::CustomImport;\ncustom_default();\n},
    'custom import that dies'         => qq{use Fake::DyingImport;\nmy \$x = 1;\n},
    'a module that will not load'     => qq{use Bogus::Not::Installed;\nmy \$x = 1;\n},
);

foreach my $case ( sort keys %allowed ) {
    is( violations( $allowed{$case} ), 0, "$case is not a violation" );
}

# The policy keeps what it found in the last document, so a second document
# alive at the same time must not get the answer of the first.
subtest 'two documents alive at once' => sub {
    my ($policy) = $critic->policies();
    my %documents = (
        used   => Perl::Critic::Document->new( -source => \qq{use POSIX ();\nPOSIX::floor(1);\n} ),
        unused => Perl::Critic::Document->new( -source => \qq{use POSIX ();\nmy \$x = 1;\n} ),
    );

    my %found;
    foreach my $name (qw{used unused}) {
        my $document = $documents{$name};
        my ($include) = @{ $document->find('PPI::Statement::Include') };
        $found{$name} = () = $policy->violates( $include, $document );
    }

    is_deeply( \%found, { used => 0, unused => 1 }, 'each document gets its own answer' );
};

is(
    violations(qq{use FindBin();  ## no critic (ProhibitUnusedImports)\nprint "hi";\n}),
    0, 'an explicit no-critic is what signs it off'
);

# The exemption list is configurable, for modules whose whole job is a side effect.
{
    my $configured = Perl::Critic->new(
        -profile         => \"[ProhibitUnusedImports]\nallow = My::Bootstrap\n",
        '-single-policy' => 'ProhibitUnusedImports',
        -severity        => 1,
        '-allow-unsafe'  => 1,
    );

    is(
        scalar $configured->critique( \qq{use My::Bootstrap();\nmy \$x = 1;\n} ),
        0, 'a configured module is exempt'
    );

    # Configuring `allow` says "this too", not "these instead" -- otherwise
    # naming one bootstrap module of your own starts reporting `use strict`.
    is(
        scalar $configured->critique( \qq{use strict;\nmy \$x = 1;\n} ),
        0, 'the default exemptions survive a configured allow'
    );
    is(
        scalar $configured->critique( \qq{use FindBin::libs;\nmy \$x = 1;\n} ),
        0, 'and so do the non-pragma ones'
    );
    is(
        scalar $configured->critique( \qq{use FindBin();\nprint "hi";\n} ),
        1, 'and nothing else got exempted along the way'
    );
}

done_testing();

1;
