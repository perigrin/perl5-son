# ABOUTME: An argument that is X // Y or a ?:, handed to a method perl finds as it runs, is the scalar itself:
# ABOUTME: the callee may store it before it reads @_, so the wire holds the scalar, where B::SoN once refused.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;

# [stdout, stderr] of $src run, or compiled with @flags
sub ran ( $src, @flags ) {
    my $f = "$dir/" . ++$n . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 20 $^X @flags $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!; local $/;
    return ( $out, <$e> // '' );
}

# $m is a name found as the program runs, so the callee is not known; `st`
# stores the variable, then reads its argument; `sa` stores through @_.
my $head = <<'EOP';
use v5.42.0; no strict; no warnings;
our (%h, @a, $x); my $m = $ENV{NOSUCH} // 'st'; my $s = $ENV{NOSUCH} // 'sa';
package O { sub new { bless {}, shift } sub st { $main::h{a} = 5; $main::a[0] = 6; $main::x = 7; my ($o, @r) = @_; "<@r>" } sub sa { $_[1] = 9; "$_[1]" } }
my $o = O->new; %h = (a => 1); @a = (2); $x = 3;
EOP

# (a third item: a list the deparser cannot spell yet, and says so; what it
# prints is checked by chalk's t2-a-method-named-at-run-time-may-be-any-sub.t)
for my $case (
    [ 'X // Y',                      'print $o->$m( $h{zz} // $h{a} ), "\n";' ],
    [ 'X // Y, a last argument',     'print $o->$m( 1, $h{a} // 0 ), "\n";' ],
    [ 'X // Y, a first of two',      'print $o->$m( $h{a} // 0, 1 ), "\n";' ],
    [ 'X || Y of variables',         'print $o->$m( $x || $a[0] ), "\n";' ],
    [ 'a ?: of an element and 0',    'print $o->$m( $x ? $h{a} : 0 ), "\n";' ],
    [ 'a ?: in a list arm',          'print $o->$m( ( $x ? ( "k", $h{a} ) : () ), 1 ), "\n";' ],
    [ '$$r',                         'my $r = \$h{a}; print $o->$m($$r), "\n";' ],
    [ 'a package variable',          'print $o->$m($x), "\n";' ],
    [ '$_ of a foreach',             'for (@a) { print $o->$m($_), "\n" }' ],
    [ '$_ stored through @_',        'for (@a) { print $o->$s($_), "\n" } print "@a\n";' ],
    [ '$$r, two of them',            'my @r = (\$h{a}, \$x); print $o->$m( ${ $r[0] }, ${ $r[1] } ), "\n";' ],
    [ '$$r stored through @_',       'my $r = \$h{a}; print $o->$s($$r), " $h{a}\n";' ],
    [ '$$r, the reference moved on', 'my $r = \$h{a}; print $o->$m( $$r, ( $r = \$a[0] ) ? 1 : 0 ), "\n";', 1 ],
    [ '$$r in a ?:',                 'my $r = \$h{a}; print $o->$m( $x ? $$r : 0 ), "\n";', 1 ],
    [ 'a store through @_',          'print $o->$s( $h{zz} // $h{a} ), " $h{a}\n";' ],
    [ 'one not there is not made',   'print $o->$m( $h{zz} // $h{yy} ), join( ",", sort keys %h ), "\n";' ],
    [ 'a list arm stored through @_', 'my $y = 4; print $o->$s( $x ? ( $y, 2 ) : () ), " $y\n"; print $o->$s( $x ? ( $x, 2 ) : () ), " $x\n";', 1 ],
    [ 'one of a call in it',         'my $y = 4; print $o->$s( $x ? ( $y, $o->$s(1) ) : () ), " $y\n";' ],
  )
{
    my ( $name, $body, $unspelled ) = @$case;
    my $src = $head . $body . "\n";
    my ( $json, $err ) = ran( $src, ( "-Mblib", "-MO=-q,SoN,sereal,not_package=SoN" ) );
    unlike $err, qr/GAP:/, "$name: built";
    my $d    = SoN::Deparse->new;
    my $text = $d->render( Sereal::Decoder->new->decode($json) );
    if ($unspelled) {
        ok !defined $text, "$name: not spelled";
        like $d->gap, qr/GAP: an AliasList .* no loop walks/, "$name: by name";
        next;
    }
    is( ( ran($text) )[0], ( ran($src) )[0], "$name: the graph's program prints what perl's does" ) or diag $text;
}

done_testing;
