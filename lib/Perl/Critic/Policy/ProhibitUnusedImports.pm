package Perl::Critic::Policy::ProhibitUnusedImports;

# ABSTRACT: An import nobody uses is a dependency nobody knew they had.

use strict;
use warnings FATAL => 'all';
no autovivification;

use 5.014;

use re '/aa';

# It defines the method import::into, so no name below spells the module.
use Import::Into;    ## no critic (ProhibitUnusedImports)
use List::Util qw{all any};
use PPI::Document;
use Readonly;
use Scalar::Util   qw{refaddr weaken};
use Text::Balanced qw{extract_bracketed};

use Perl::Critic::Utils qw{ :severities :classification :ppi };
use parent              qw{Perl::Critic::Policy};

=head1 Perl::Critic::Policy::ProhibitUnusedImports

A C<use> nobody uses costs load time, drags a prerequisite along behind it, and
tells the next reader something about this file that isn't true:

    use FindBin();          # ...and $FindBin::Bin appears nowhere below
    use POSIX qw{floor};    # ...and floor() is never called

They accumulate. A sub gets rewritten, the import that fed it stays, and a year
later somebody is keeping a module in F<Makefile.PL> for the sake of a line that
does nothing.

This resolves each imported name and looks for a use of it in the rest of the
document:

=over 4

=item C<use Module LIST>

Each name in the list has to appear -- as a call, a symbol, or after an C<&>.
A name counts in the code that PPI leaves inside a token, too: the
replacement of an C<s///e>, and a C<@{[ ]}> or C<${\ }> block in an
interpolating string.

=item C<use Module;>

Whatever C<@EXPORT> says, if the module can be loaded and says anything.  A
module with an C<import> of its own and an empty C<@EXPORT>, as Sub::Exporter
and Moose make them, is imported into a package of the policy's, and the names
that the import puts there are its defaults.  With no default at all this is
the same case as the next one.

=item C<use Module qw{-option};>

A list of options only, each with a leading C<->, such as
C<use English qw{-no_match_vars};>.  The options change how the module imports
its defaults, so this is the case above.  An option beside a name or a tag
imports nothing of its own.

=item C<use Module ();>

Nothing is imported, so the module's own name has to appear: C<Module::thing>,
C<< Module->method >>, or C<$Module::VAR>.

=back

=head2 PROHIBITED

    use FindBin();
    print "hello\n";                    # nothing named FindBin below

    use List::Util qw{first any};
    my @x = grep { $_ } @y;             # neither one called

=head2 ALLOWED

    use FindBin();
    print $FindBin::Bin;

    use List::Util qw{any};
    return any { $_ } @list;

Pragmas and other modules whose entire job is a side effect are exempt; see
C<allow> below.

=head2 CONFIGURATION

=over 4

=item C<allow>

Space separated list of modules that are never reported, because importing them
I<is> the point. Adds to the built-in list rather than replacing it, so you name
only what is yours:

    [ProhibitUnusedImports]
    allow = My::Company::Bootstrap

The built-in list is the pragmas plus the usual side-effect modules:

    strict warnings utf8 feature lib autodie parent base constant re
    vars subs overload open integer bytes locale sigtrap version experimental
    Filter::Simple Carp::Always FindBin::libs Test::NoWarnings
    Test2::Plugin::NoWarnings Mojo::Base

Test::NoWarnings and Test2::Plugin::NoWarnings install a check of the warnings
of the whole test from their import.  Mojo::Base takes flags, such as C<-base>
and C<-signatures>, which turn on features and set C<@ISA> rather than name
symbols.

An import of C<import> or C<unimport>, as in C<use Exporter qw{import}>, is
never reported, whatever the module.  perl calls those methods when another
file uses or unuses this package, so the file that imports them never calls
them.

=back

=head2 CAVEATS

Modules exporting into a namespace this file only reaches at runtime -- a
symbolic call, a string C<eval>, an C<AUTOLOAD> -- read as unused, because the
source does not say otherwise. Add them to C<allow>.

Loading the module to read its C<@EXPORT> means running its top-level code,
and a module with an C<import> of its own also has that C<import> run once in
the process.  So this policy is unsafe by Perl::Critic's definition and needs
C<--allow-unsafe>. When the module will not load, or its C<import> dies, its
default exports are unknown and the C<use Module;> case is skipped rather than
guessed at.

=cut

Readonly::Scalar my $DESC => q{Unused import};
Readonly::Scalar my $EXPL => q{Remove it, or the prerequisite it drags along outlives the code that wanted it};

Readonly::Scalar my $DEFAULT_ALLOW => join ' ', qw{
  strict warnings utf8 feature lib autodie parent base constant re
  vars subs overload open integer bytes locale sigtrap version experimental
  Filter::Simple Carp::Always FindBin::libs Test::NoWarnings
  Test2::Plugin::NoWarnings Mojo::Base
};

Readonly::Array my @INTERPOLATING => qw{
  PPI::Token::Quote::Double
  PPI::Token::Quote::Interpolate
  PPI::Token::QuoteLike::Backtick
  PPI::Token::QuoteLike::Command
  PPI::Token::QuoteLike::Readline
  PPI::Token::HereDoc
};

=head2 METHODS

=head3 supported_parameters

C<allow>, the modules that are never reported, added to the built-in list.

Returns a list of HashRef, one for each parameter.

    my @parameters = $policy->supported_parameters();

=cut

sub supported_parameters {
    return (
        {
            name           => 'allow',
            description    => 'Modules that are never reported as unused, in addition to the built-in list.',
            default_string => $DEFAULT_ALLOW,
            behavior       => 'string list',
        }
    );
}

=head3 initialize_if_enabled

Folds the built-in exemptions back into whatever C<allow> was configured with,
so a user's list adds to the defaults instead of replacing them.

Returns Bool, what L<Perl::Critic::Policy> returns: true to keep the policy.

    my $enabled = $policy->initialize_if_enabled($config);

=cut

sub initialize_if_enabled {
    my ( $self, $config ) = @_;

    # 'string list' hands us the configured value in place of the default, and
    # a user naming one bootstrap module of their own did not mean to start
    # reporting `use strict`.
    $self->{_allow}{$_} = 1 for split m/\s+/xs, $DEFAULT_ALLOW;

    return $self->SUPER::initialize_if_enabled($config);
}

=head3 default_severity

Low: an import that nothing uses costs a load and a reader, and breaks nothing.

Returns Int, the severity.

    my $severity = $policy->default_severity();

=cut

sub default_severity { return $SEVERITY_LOW }

=head3 default_themes

C<maintenance> and C<performance>.

Returns a list of Str, the themes.

    my @themes = $policy->default_themes();

=cut

sub default_themes { return qw(maintenance performance) }

=head3 applies_to

PPI::Statement::Include, the statement of a C<use>.

Returns Str, the class of PPI element that L</violates> gets.

    my $class = $policy->applies_to();

=cut

sub applies_to { return 'PPI::Statement::Include' }

=head3 is_safe

False. Reading C<@EXPORT> means loading the module, which runs its top-level
code, so this policy needs C<--allow-unsafe>.

Returns Bool, always false.

    my $safe = $policy->is_safe();

=cut

sub is_safe { return 0 }

=head3 violates

A violation for a C<use> whose imports appear nowhere else in the document.
For a C<use> that imports nothing, the module's own name must appear.

Returns a Perl::Critic::Violation object, or nothing when the statement passes.

    my @violations = $policy->violates( $elem, $doc );

=cut

sub violates {
    my ( $self, $elem, $document ) = @_;

    return if $elem->type() ne 'use';

    # `use 5.014` and friends are a version check, not an import.  PPI gives
    # those an empty module and a version, rather than no module at all.
    my $module = $elem->module();
    return if ( $module // q{} ) eq q{};
    return if $elem->version();
    return if $self->{_allow}{$module};

    my @imports = $self->_imported_names( $elem, $module );
    return if !defined $imports[0] && @imports;    # a tag we could not expand

    # Nothing came in, so the only reason to have loaded it is to name it.
    return $self->violation( $DESC, $EXPL, $elem )
      if !@imports && !$self->_module_referenced( $document, $elem, $module );

    return if !@imports;

    # perl calls these when another file uses this package, so no call is written.
    return if any { $_ eq 'import' || $_ eq 'unimport' } @imports;

    my $used = $self->_used_names( $document, $elem );
    foreach my $name (@imports) {
        return if $used->{$name};
    }

    # Nothing it brought in is called anywhere, and it may still be here for
    # its own name's sake.
    return if $self->_module_referenced( $document, $elem, $module );
    return $self->violation( $DESC, $EXPL, $elem );
}

# The names this statement puts into our namespace.
sub _imported_names {
    my ( $self, $elem, $module ) = @_;

    my @listed = _literal_arguments($elem);

    # `use Module ();` -- an explicit empty list imports nothing.
    return () if !@listed && _has_empty_list($elem);

    # A list of options only, such as English's -no_match_vars, changes how
    # the module imports its defaults, and still imports them.
    @listed = () if @listed && all { m/\A-/xs } @listed;

    if (@listed) {
        my ( @names, @tags );
        foreach my $item (@listed) {
            $item =~ m/\A[:-]/xs ? push( @tags, $item ) : push( @names, $item );
        }

        # A tag stands for a list only the module knows.  Expand it if we can
        # load the module, and say so with a single undef if we cannot, so the
        # caller leaves the statement alone rather than guessing.
        foreach my $tag (@tags) {
            next if $tag =~ m/\A-/xs;    # -norequire and friends are not imports
            my @expanded = _tag_exports( $module, $tag ) or return (undef);
            push @names, @expanded;
        }

        return map { _strip_sigil($_) } @names;
    }

    # No list at all: whatever the module imports by default, if it will tell us.
    my @defaults = _default_exports($module);
    return (undef) if @defaults && !defined $defaults[0];
    return map { _strip_sigil($_) } @defaults;
}

# The names behind an import tag, out of the module's %EXPORT_TAGS.
sub _tag_exports {
    my ( $module, $tag ) = @_;

    $tag =~ s/\A://xs;
    return () if !_load($module);

    my $tags  = do { no strict 'refs'; \%{"${module}::EXPORT_TAGS"} };
    my $names = $tags->{$tag};
    return () if ref $names ne 'ARRAY';
    return @$names;
}

sub _strip_sigil {
    my ($name) = @_;
    $name =~ s/\A[\$\@\%\&\*]//xs;
    return $name;
}

# Every literal in the import list, from a qw() or a run of quoted strings.
sub _literal_arguments {
    my ($elem) = @_;

    my @args;
    foreach my $token ( $elem->schildren() ) {
        if ( $token->isa('PPI::Token::QuoteLike::Words') ) {
            push @args, $token->literal();
        }
        elsif ( $token->isa('PPI::Token::Quote') ) {
            push @args, $token->string();
        }
        elsif ( $token->isa('PPI::Structure::List') ) {
            foreach my $inner ( @{ $token->find('PPI::Token::Quote') || [] } ) {
                push @args, $inner->string();
            }
            foreach my $inner ( @{ $token->find('PPI::Token::QuoteLike::Words') || [] } ) {
                push @args, $inner->literal();
            }
        }
    }

    return grep { ( $_ // q{} ) ne q{} } @args;
}

sub _has_empty_list {
    my ($elem) = @_;

    foreach my $token ( $elem->schildren() ) {
        next if !$token->isa('PPI::Structure::List');
        return !$token->schildren() ? 1 : 0;
    }
    return 0;
}

# What `use Module;` imports: @EXPORT, or what an import of the module's own
# puts into a package.  A single undef means that nobody can know.
sub _default_exports {
    my ($module) = @_;

    return (undef) if !_load($module);

    my $exports = do { no strict 'refs'; \@{"${module}::EXPORT"} };
    return @{$exports} if @{$exports};

    my $import = $module->can('import');
    return () if !$import;
    return () if $INC{'Exporter.pm'} && $import == Exporter->can('import');

    return _probed_exports($module);
}

# The names that the import of the module puts into an empty package.  The
# import runs once a process for each module, because it can have effects
# outside that package, such as the metaclass that Moose makes.
sub _probed_exports {
    my ($module) = @_;

    state %probed;
    return @{ $probed{$module} } if $probed{$module};

    my $probe = __PACKAGE__ . "::Probe::$module";
    my @names = (undef);
    {
        local $SIG{__WARN__} = sub { };
        if ( eval { $module->import::into($probe); 1 } ) {
            my $stash = do { no strict 'refs'; \%{"${probe}::"} };
            @names = grep { !m/::\z/xs && $_ ne 'ISA' && $_ ne 'BEGIN' } keys %{$stash};
        }
    }

    $probed{$module} = \@names;
    return @names;
}

sub _load {
    my ($module) = @_;

    my $path = $module;
    $path =~ s{::}{/}gxs;
    $path .= '.pm';

    return 1 if $INC{$path};

    local $SIG{__WARN__} = sub { };
    return eval { require $path; 1 } ? 1 : 0;
}

# Is any name imported by $elem actually used elsewhere in the file?
sub _used_names {
    my ( $self, $document, $elem ) = @_;

    my ( $words, $symbols, $interpolated ) = $self->_mentions( $document, $elem );

    my %used;
    foreach my $name ( @{$words} ) {
        $name =~ s/\A.*:://xs;
        $used{$name} = 1;
    }
    foreach my $name ( @{$symbols} ) {
        $name =~ s/\A[\$\@\%\&\*]//xs;
        $name =~ s/\A.*:://xs;
        $used{$name} = 1;
    }
    foreach my $name ( @{$interpolated} ) {
        $name =~ s/\A.*:://xs;
        $used{$name} = 1;
    }

    return \%used;
}

# Is the module named anywhere else -- Module::thing, Module->new, $Module::VAR?
sub _module_referenced {
    my ( $self, $document, $elem, $module ) = @_;

    # Another `use Foo::Bar;` is not a use of Foo.  Without this, one unused
    # import hides behind a sibling whose name happens to start the same way,
    # which is exactly the case this policy exists to find.
    # A `require Module;` of this module is not one either, but `Module->new`
    # below it is.
    my %other_modules;
    foreach my $include ( @{ $document->find('PPI::Statement::Include') || [] } ) {
        next if $include == $elem;
        my $name = $include->module();
        $other_modules{$name} = 1 if ( $name // q{} ) ne q{} && $name ne $module;
    }

    my ( $words, $symbols, $interpolated ) = $self->_mentions( $document, $elem );
    foreach my $content ( @{$words} ) {
        next     if $other_modules{$content};
        return 1 if $content eq $module || $content =~ m/\A\Q$module\E::/xs;
    }
    foreach my $symbol ( @{$symbols} ) {
        return 1 if $symbol =~ m/\A[\$\@\%\&\*]\Q$module\E::/xs;
    }
    foreach my $name ( @{$interpolated} ) {
        return 1 if $name =~ m/\A\Q$module\E::/xs;
    }

    return 0;
}

# The text of the words, the symbols and the interpolated names outside $elem,
# as three ArrayRefs.
sub _mentions {
    my ( $self, $document, $elem ) = @_;

    my $id      = refaddr $elem;
    my %of_kind = map { $_ => [] } qw{word symbol interpolated};
    foreach my $mention ( @{ $self->_document_mentions($document) } ) {
        my ( $kind, $text, $owner ) = @{$mention};
        push @{ $of_kind{$kind} }, $text if $owner != $id;
    }

    return @of_kind{qw{word symbol interpolated}};
}

# Every mention in the document, each as [kind, text, owner], where owner is
# the refaddr of the use, no or require statement that holds it, or 0.  The
# mentions come from the document and from the code that PPI keeps as text in
# one token: the replacement of an s///e, and a ${ } or @{ } block in an
# interpolating string, which are parsed in turn.  Words that name the module
# of a use, a no or a require are left out.
#
# Perl::Critic asks about each use statement of one document in a row, so the
# list for the last document is kept, with a weak reference to the document.
sub _document_mentions {
    my ( $self, $document ) = @_;

    my $cache = $self->{_mentions} // {};
    return $cache->{list} if $cache->{document} && refaddr $cache->{document} == refaddr $document;

    my @mentions;
    for ( my ( $item, @pending ) = ( [ $document, 0 ] ); $item; $item = shift @pending ) {
        my ( $node, $outer ) = @{$item};

        foreach my $word ( @{ $node->find('PPI::Token::Word') || [] } ) {
            next if _names_an_include($word);
            push @mentions, [ 'word', $word->content(), $outer || _owner($word) ];
        }
        foreach my $symbol ( @{ $node->find('PPI::Token::Symbol') || [] } ) {
            push @mentions, [ 'symbol', $symbol->symbol(), $outer || _owner($symbol) ];
        }
        foreach my $code ( _code_in_tokens( $node, $outer, \@mentions ) ) {
            my ( $text, $owner ) = @{$code};
            my $fragment = PPI::Document->new( \$text ) or next;
            push @pending, [ $fragment, $owner ];
        }
    }

    $self->{_mentions} = { document => $document, list => \@mentions };
    weaken( $self->{_mentions}{document} );
    return \@mentions;
}

# The code that PPI keeps as text in the tokens of one node, each as
# [text, owner].  The names that an interpolating string names outside its
# blocks go onto the mentions as it reads them.  PPI hands a string back as
# one token, so "$FindBin::Bin/../lib" contains no Symbol to find, and the
# import that provided it would read as unused.
sub _code_in_tokens {
    my ( $node, $outer, $mentions ) = @_;

    my @code;
    foreach my $substitute ( @{ $node->find('PPI::Token::Regexp::Substitute') || [] } ) {
        my %modifiers = $substitute->get_modifiers();
        next if !$modifiers{e};
        push @code, [ $substitute->get_substitute_string(), $outer || _owner($substitute) ];
    }

    foreach my $class (@INTERPOLATING) {
        foreach my $token ( @{ $node->find($class) || [] } ) {
            my $owner   = $outer || _owner($token);
            my $content = $token->can('heredoc') ? join( q{}, $token->heredoc() ) : $token->content();

            foreach my $name ( $content =~ m/ [\$\@] \{? (\w+ (?: ::\w+ )*) /gxs ) {
                push @{$mentions}, [ 'interpolated', $name, $owner ];
            }
            while ( $content =~ m/ [\$\@] (?= \{ ) /gxs ) {
                my ($block) = extract_bracketed( substr( $content, pos $content ), '{}' );
                push @code, [ substr( $block, 1, -1 ), $owner ] if ( $block // q{} ) ne q{};
            }
        }
    }

    return @code;
}

# Is the word the module of a use, a no or a require?
sub _names_an_include {
    my ($word) = @_;

    my $statement = $word->parent();
    return 0 if !$statement || !$statement->isa('PPI::Statement::Include');
    return ( $statement->module() // q{} ) eq $word->content() ? 1 : 0;
}

# The refaddr of the use, no or require statement that holds the token, or 0.
sub _owner {
    my ($token) = @_;

    for ( my $node = $token->parent(); $node; $node = $node->parent() ) {
        return refaddr $node if $node->isa('PPI::Statement::Include');
    }
    return 0;
}

1;
