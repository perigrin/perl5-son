# ABOUTME: A followed module's file-level `my` that its subs use is a location named by the module's file,
# ABOUTME: stored on the wire by the file's own code; two of one name in one file are two, each named.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT: `my $DEFAULT = '/usr/bin/lli'; sub path { $ENV{LLI} // $DEFAULT }`
# in a module refused every program reaching it ("file-level code beyond plain
# `our` data") -- 414 of chalk's 627 t/bootstrap/ir files. And a LexicalAccess
# said only `file: 1`, so a module's `$x` and the program's were one name.
# docs/plans/2026-09-29-a-named-sub-shares-the-file-lexical.md, per file.

my $dir = tempdir( CLEANUP => 1 );
sub module ( $name, $src ) {
    open my $o, '>', "$dir/$name.pm" or die $!;
    print $o "package $name;\n$src\n1;\n";
    close $o;
}
module( 'FPriv',  'my $priv = 5; my %h = (a => 1); my @l = (2, 3); sub priv { $priv } sub bump { $priv++; "$h{a}@l" }' );
module( 'FTwo',   '{ my $x = 1; sub a { $x } } { my $x = 2; sub b { $x } }' );
module( 'FRe',    'my $re = qr/a/; sub m { "a" =~ $re }' );
module( 'FUndef', 'my $n; sub inc { ++$n }' );
# (POSIX's %replacement: `bsearch => \'not supplied'`, a reference to a plain value)
module( 'FSref',  'my %r = (a => \\"x", b => undef); sub get { ${ $r{a} } }' );

my $n = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o "use lib '$dir'; $src";
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null);
    return eval { Sereal::Decoder->new->decode($json) } // {};
}
sub lexicals ($nodes) {
    return [ sort map { join ' ', $_->{fields}{file}, "$_->{fields}{sigil}$_->{fields}{symbol}" }
        grep { $_->{op} eq 'LexicalAccess' && $_->{fields}{file} } @$nodes ];
}

{   my $w = wire('use FPriv; FPriv::bump(); print FPriv::priv(), "\n";');
    my $path = "$dir/FPriv.pm";
    is $w->{start_up} // '', '', 'not refused';
    is lexicals( $w->{methods}{'FPriv::priv'}{nodes} ), ["$path \$priv"], "the sub's read is the module file's";
    is lexicals( $w->{methods}{'FPriv::bump'}{nodes} ), [ "$path \$priv", "$path \%h", "$path \@l" ], '...each of them';
    my @b = grep { $_->{phase} eq 'BEGIN' } ( $w->{phase_blocks} // [] )->@*;
    my ($start) = grep { grep { $_->{op} eq 'LexicalAccess' } $_->{nodes}->@* } @b;
    ok $start, 'a start-up block stores them';
    is lexicals( $start ? $start->{nodes} : [] ), [ "$path \$priv", "$path \%h", "$path \@l" ], '...by the same names';
    is [ sort map { $_->{fields}{value} } grep { $_->{op} eq 'Constant' && defined $_->{fields}{value} } ( $start // { nodes => [] } )->{nodes}->@* ],
        bag { item $_ for qw(1 2 3 5 a); etc() }, '...with their values at CHECK';
}
{   my $w = wire('my $priv = 1; sub p { $priv } use FPriv; print p(), FPriv::priv(), "\n";');
    is lexicals( $w->{methods}{'main::p'}{nodes} ), ['1 $priv'], "the program's own stays file 1";
}
{   my $w = wire('use FTwo; print FTwo::a(), FTwo::b(), "\n";');
    is [ map { lexicals( $w->{methods}{$_}{nodes} ) } qw(FTwo::a FTwo::b) ], [ ["$dir/FTwo.pm \$x"], ["$dir/FTwo.pm \$x__2"] ], 'two of one name in one file: two';
    my ($start) = grep { lexicals( $_->{nodes} )->@* } ( $w->{phase_blocks} // [] )->@*;
    is lexicals( $start ? $start->{nodes} : [] ), [ "$dir/FTwo.pm \$x", "$dir/FTwo.pm \$x__2" ], '... each stored by the file';
}
{   my $w = wire('use FRe; print FRe::m(), "\n";');
    is $w->{refused}{'FRe::m'}, undef, 'a value not plain data (a qr): not refused';
    is lexicals( $w->{methods}{'FRe::m'}{nodes} ), ["$dir/FRe.pm \$re"], '... read as the file\'s';
    ok scalar( grep { grep { ( $_->{fields}{const_type} // '' ) eq 'regex' } $_->{nodes}->@* } ( $w->{phase_blocks} // [] )->@* ), '... stored by its code';
}
{   my $w = wire('use FUndef; FUndef::inc(); print FUndef::inc(), "\n";');
    is $w->{start_up} // '', '', 'an undef one: not refused';
    is lexicals( $w->{methods}{'FUndef::inc'}{nodes} ), ["$dir/FUndef.pm \$n"], '...and named by its file';
}
{   my $w = wire('use FSref; print FSref::get(), "\n";');
    ok !exists $w->{refused}{'FSref::get'}, 'a reference to a plain value: not refused' or diag $w->{refused}{'FSref::get'};
    is $w->{start_up} // '', '', '...nor its start-up';
}
done_testing;
