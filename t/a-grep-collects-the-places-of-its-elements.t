# ABOUTME: grep returns its elements' scalars, not their values: the wire's grep collector
# ABOUTME: appends each kept element's PLACE (Subscript place), so a block that writes $_ is lowered.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# FOUND COMPILING CHALK'S lib/: 50 subs were refused as "a grep whose block
# writes $_, read as a list" -- the collector appended each element's VALUE,
# read when the walk read it, and a store through $_ (or through a callee
# that may store into its argument) after that read was lost. perl's grep
# returns the element scalars themselves: `grep { $_ .= "x"; 1 } @a` gives
# "px qx", and a callee storing into $a[0] before the list is read is seen
# ("7,2"). The collector now appends the element's place.

my $dir = tempdir( CLEANUP => 1 );
sub produce ($src) {
    my $f = "$dir/g" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh "use v5.42.0;\n$src"; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err  = do { open my $e, '<', "$dir/err" or die; local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
    return ( $json, $err );
}
# each grep ListAppend's element input, as a node
sub kept ($json) {
    my $j = eval { Sereal::Decoder->new->decode($json) } // return;
    my @k;
    for my $m ( values $j->{methods}->%* ) {
        my %n = map { $_->{id} => $_ } $m->{nodes}->@*;
        push @k, map { $n{ $_->{inputs}[1] } }
            grep { $_->{op} eq 'ListAppend' && ( $_->{fields}{collector} // '' ) eq 'grep' } $m->{nodes}->@*;
    }
    return @k;
}

my %case = (
    'a callee that stores into an element' => <<'P',
package O; sub new { bless {v=>$_[1]}, $_[0] } sub keep { ${$main::r} = O->new(7) if $_[0]{v} == 2; 1 }
package main;
my @a = (O->new(1), O->new(2)); our $r = \$a[0]; my $m = "keep";
my @g = grep { $_->$m() } @a; print join(",", map { $_->{v} } @g), "\n";
P
    'a block that writes $_' => <<'P',
my @a = ("p", "q"); my @g = grep { $_ .= "x"; 1 } @a; print "@g | @a\n";
P
    'over a call\'s returned list' => <<'P',
package O; sub new { bless {v=>$_[1]}, $_[0] } sub ok { $_[0]{v} > 1 }
package M; sub classes { (O->new(1), O->new(2), O->new(3)) }
package main;
my $mop = bless {}, 'M'; my $m = "ok";
my @g = grep { $_->$m() } $mop->classes; print scalar(@g), " ", join(",", map { $_->{v} } @g), "\n";
P
    'a store into a hash the list does not name' => <<'P',
my @a = (1, 2, 1); my %seen; my @g = grep { !$seen{$_}++ } @a; print "@g\n";
P
    # (a list of elements written out, the block storing into their
    # aggregate: each read again after the pass, as a value -- ttrf499; as
    # places, chalk cannot alias an element read at no version)
    'a list of elements whose aggregate the block stores' => <<'P',
my @x = (1, 2); print join(",", grep { $x[0] = 9; 1 } $x[0]), "\n";
P
    'a plain predicate' => <<'P',
my @a = (1, 2, 3, 4); my @g = grep { $_ % 2 } @a; print "@g\n";
P
);
for my $name ( sort keys %case ) {
    my ( $json, $err ) = produce( $case{$name} );
    is $err, '', "grep, $name: not refused";
    my @k = kept($json);
    ok @k, '... a grep collector on the wire';
    # (a block that stores nothing the list names appends the value: nothing
    # can change the element between its read and grep's return, and the
    # deparser spells it)
    my $place = $name =~ /plain|does not name|list of elements/ ? 0 : 1;
    is [ map { [ $_->{op}, $_->{fields}{place} ? 1 : 0 ] } @k ], [ map { [ 'Subscript', $place ] } @k ],
        $place ? '... each kept element appended as its place' : '... each kept element appended as its value';
}

# THE DEPARSER spells it as references to them: as a list, each element was
# copied as the pass appended it ("1,2" for perl's "7,2").
my ( $json, $err ) = produce( $case{'a callee that stores into an element'} );
my $d   = SoN::Deparse->new;
my $out = $d->render( Sereal::Decoder->new->decode($json) );
ok defined $out, 'the deparser renders a grep of places' or diag $d->gap;
sub output ($src) { open my $h, '>', "$dir/o.pl" or die $!; print $h $src; close $h; scalar qx($^X $dir/o.pl 2>&1) }
is output($out), output( $case{'a callee that stores into an element'} ), '... as perl';

done_testing;
