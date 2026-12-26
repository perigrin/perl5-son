# ABOUTME: A block eval whose body makes a value that may die says so on its join, so a
# ABOUTME: consumer that cannot see an unused one (it is not in the graph) still knows.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub eval_regions ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>/dev/null);
    unlink $f;
    my $data = Sereal::Decoder->new->decode($j);
    return [ map { $_->{fields}{eval_may_die} ? 1 : 0 }
        grep { $_->{op} eq 'Region' && defined $_->{fields}{eval_entry} }
        $data->{methods}{'main::__PROGRAM__'}{nodes}->@* ];
}

# AN UNUSED DIVISION STILL DIES. `eval { my $q = 1 / $z; 1 }` is undef for a
# zero $z. A division that may fault is pinned where it stands, on the body's
# chain, so it is in the graph and dies there: nothing dropped, nothing marked.
is eval_regions(q{my $z = $ENV{NO_SUCH_VAR} // 0; my $r = eval { my $q = 1 / $z; 1 }; print defined $r ? 1 : 0;}),
    [0], 'an unused division by a variable stands on the chain';
is eval_regions(q{my $z = $ENV{NO_SUCH_VAR} // 0; my $r = eval { my $q = 7 % $z; 1 }; print defined $r ? 1 : 0;}),
    [0], 'and a modulus';
# AN UNUSED REFERENCE TO AN ARRAY ELEMENT is in the graph: it stands where it
# is taken, on the body's chain, naming its site, and dies there -- the eval
# catches it as it catches a die. Nothing is dropped, so nothing is marked.
is eval_regions(q{my @a = (1, 2); my $r = eval { my $p = \$a[-5]; 1 }; print defined $r ? 1 : 0;}),
    [0], 'an unused reference to an array element stands on the chain';
{
    my $f = "$dir/r.pl";
    open my $fh, '>', $f or die $!; print $fh q{my @a = (1, 2); my $r = eval { my $p = \$a[-5]; 1 }; print defined $r ? 1 : 0;}; close $fh;
    my $data = Sereal::Decoder->new->decode(scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>/dev/null));
    my @r = grep { $_->{op} eq 'Ref' } $data->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    ok @r == 1 && defined $r[0]{control_in} && defined $r[0]{fields}{line}, 'on the chain, naming its site';
}
is eval_regions(q{my %h = (a => 1); my $r = eval { my $p = \$h{b}; 1 }; print defined $r ? 1 : 0;}),
    [0], 'a reference to a hash element cannot die';
# A literal nonzero divisor cannot die; nor can an eval with no division.
is eval_regions(q{my $x = $ENV{NO_SUCH_VAR} // 6; my $r = eval { $x / 2 }; print $r;}),
    [0], 'a division by a literal';
is eval_regions(q{my $r = eval { 1 }; print $r;}), [0], 'no division';

done_testing;
