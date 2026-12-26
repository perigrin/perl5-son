# ABOUTME: A loop over what sort, reverse, grep or values hands on, whose body may store any element, walks
# ABOUTME: an AliasList of it: the elements' own scalars, taken once before the loop, not copies.
use 5.42.0;
use utf8;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();

# Chalk::IR::Serialize::WireAliases::check is `for my $c (sort {...} grep {...}
# values $by{$g}->%*) { ... $f->(...) }`: refused, for $f may store a value of
# the hash and perl's $c is that value's scalar. The wire says so instead
# (perigrin, 2026-12-22: AliasList may hold any list perl aliases).
my $dir = File::Temp->newdir;
my sub graph ($list, $body = '$k->($h); $o .= $c;') {
    open my $h, '>', "$dir/p.pl" or die $!;
    print $h "use v5.36;\nsub f (\$h, \$k) { my \$o = ''; for my \$c ($list) { $body } \$o }\nf( [], sub (\$x) { 1 } );\n";
    close $h;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err);
    my $err = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> };
    my $g = Sereal::Decoder->new->decode( $json || '{}' )->{methods}{'main::f'} or return ( undef, $err );
    return { map { ( $_->{id} => $_ ) } $g->{nodes}->@* };
}
# what an AliasList is of, down through the calls: "sort<values<%>>"
my sub said ($by, $id) {
    my $n = $by->{$id} // return '?';
    my $in = $n->{inputs} // [];
    return "$n->{fields}{name}<" . join( ',', map { __SUB__->( $by, $_ ) } @$in ) . '>' if $n->{op} eq 'Call';
    return $n->{fields}{sigil} if $n->{op} eq 'PostfixDeref';
    if ( $n->{op} eq 'Phi' ) {
        my ($app) = grep { $_ && $_->{op} eq 'ListAppend' } map { $by->{$_} } @$in or return 'Phi';
        my $kept = $by->{ $app->{inputs}[1] };
        return "$app->{fields}{collector}" . ( $kept->{fields}{place} ? '@' : '=' ) . '<' . __SUB__->( $by, $kept->{inputs}[0] ) . '>';
    }
    return "$n->{op}<" . join( ',', map { __SUB__->( $by, $_ ) } @$in ) . '>' if $n->{op} =~ /\A(?:AliasList|ArrayLiteral)\z/;
    return $n->{op};
}
# the list the foreach reads its item of
my sub walked ($by) {
    my %app = map { ( $_->{inputs}[1] => 1, ( $_->{inputs}[2] // '' ) => 1 ) } grep { $_->{op} eq 'ListAppend' } values %$by;
    my %l = map { ( said( $by, $_->{inputs}[0] ) => 1 ) } grep { $_->{op} eq 'Subscript' && !$app{ $_->{id} } } values %$by;
    return ( sort { length $b <=> length $a } keys %l )[0];
}

for (
    [ 'sort { $a <=> $b } values $h->%*',               'AliasList<sort<values<%>>>' ],
    [ 'sort { $a <=> $b } $h->@*',                      'AliasList<sort<@>>' ],
    [ 'reverse 1, $h->@*',                              undef ],
    [ 'reverse( sort { $a <=> $b } $h->@* )',           undef ],
    [ 'grep { $_ } values $h->%*',                      'grep@<AliasList<values<%>>>' ],
    [ 'sort { $a <=> $b } grep { $_ } values $h->%*',   'AliasList<sort<grep@<AliasList<values<%>>>>>' ],
    [ 'sort { $a <=> $b } grep { $_ } $h->@*',          'AliasList<sort<grep@<AliasList<@>>>>' ],
    [ 'grep { $_ } sort { $a <=> $b } $h->@*',          'grep@<AliasList<sort<@>>>' ],
) {
    my ( $list, $want ) = @$_;
    my ( $by, $err ) = graph($list);
    ok( $by, "built: $list" ) or do { diag $err; next };
    is walked($by), $want, '... walking its aliases' if defined $want;
}

# (nothing stores: the list's values are its aliases' -- no AliasList)
my ($quiet) = graph( 'sort { $a <=> $b } values $h->%*', '$o .= $c;' );
is [ grep { $_->{op} eq 'AliasList' } values %$quiet ], [], 'a body that stores nothing walks the list itself';

# (new values, no one's aliases)
my ($keys) = graph('sort keys $h->%*');
is [ grep { $_->{op} eq 'AliasList' } values %$keys ], [], 'sort keys hands on new values';

# A STORE THROUGH THE ALIAS is the aggregate's: a read after the loop is made
# after the store, not of the elements as first built.
my sub reads_after_the_loop ($src) {
    open my $h, '>', "$dir/p.pl" or die $!;
    print $h "use v5.36;\nsub f { $src }\nf( sub { \$_[0] += 10 } );\n";
    close $h;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err);
    my $g = Sereal::Decoder->new->decode( $json || '{}' )->{methods}{'main::f'} or return 'refused: ' . do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> };
    my %by = map { ( $_->{id} => $_ ) } $g->{nodes}->@*;
    my ($join) = grep { $_->{op} eq 'Call' && $_->{fields}{name} eq 'join' } values %by or return 'no join';
    # (past the EntryWrite that puts `$_` back)
    my sub after ($m) { $m = $by{ $m->{mem_in} } while $m && $m->{op} eq 'EntryWrite'; return $m && $m->{op} eq 'Phi' }
    return join ',', map { my $n = $by{$_}; $n->{op} . ( defined $n->{mem_in} && after( $by{ $n->{mem_in} } ) ? ' after the loop' : '' ) }
 $join->{inputs}->@[ 1 .. $join->{inputs}->$#* ];
}
for my $loop (
    'for my $x ( sort { $a <=> $b } @a ) { $x += 10 }',
    'for my $x ( reverse( sort { $a <=> $b } @a ) ) { $x += 10 }',
    '$_ += 10 for reverse 0, @a;',
    '$_ += 10 for sort @a;',
    'for my $x ( sort @a ) { my $r = \$x; $$r = 5 }',
    'for my $x ( sort @a ) { $k->($x) }',
    'for my $x ( grep { $_ > 1 } sort @a ) { $k->($x) }',
    'my @b = map { $k->($_); 1 } sort @a;',
    'my @b = map { $k->($_); 1 } grep { $_ > 1 } @a;',
    'my @b = map { $_ += 10 } grep { $_ > 1 } @a;',
) {
    is reads_after_the_loop("my \$k = shift; my \@a = ( 2, 1, 3 ); $loop join ',', \@a"), 'PostfixDeref after the loop', $loop;
}

done_testing;
