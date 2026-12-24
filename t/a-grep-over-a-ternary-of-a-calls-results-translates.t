# ABOUTME: A grep over a grep over a ?: whose arms are a known call's results, an array or () translates
# ABOUTME: where the outer block stores only its own `my`s: no SV it hands on is one of them.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >$f.json);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
my $gap = qr/GAP: a foreach, map or grep over the scalars sort, grep or reverse hand on/;
# (FOUND SELF-HOSTING: chalk's WireReads.pm check, `$stores_beyond_own`)
my $prog = q{use v5.36;
sub targets ($n) { ($n->{a}, $n->{b}) }
my %by = (1 => { op => 'S', in => 2 }, 2 => { op => 'X' });
my @nodes = ({ op => 'Assign', a => 1, b => 2 }, { op => 'Call', inputs => [2, [3]] });
my $c = grep { my ( $op, $in ) = ( $_->{op}, $_->{inputs} // [] );
    grep { my ( $t, $e ) = ( $by{$_}, 0 ); ( $t, $e ) = ( $by{ $t->{in} }, 1 ) while $t && $t->{op} eq 'S'; BODY }
    grep { defined && !ref } ( $op eq 'Assign' ? targets($_) : $op eq 'Call' ? @$in : () ) } @nodes;
print "$c\n";
};
unlike wire_err( $prog =~ s/BODY/\$e/r ), $gap, 'the outer block stores only its own mys: translates';
# (one storing `$_` -- an alias of @$in's element -- chalk's wire invariant L11
# refuses: t/bootstrap/ir/t2-an-lvalue-ternary-is-a-place-select.t)
done_testing;
