# ABOUTME: `$self->m` in a class nothing subclasses, in a program that can make no class later,
# ABOUTME: is a direct call of the one sub it can reach; a subclass or a string eval keeps it a method.
use 5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub wire ($src) {
    my $f = "$dir/p.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    my $err = do { local $/; <$e> };
    return ( eval { Sereal::Decoder->new->decode($j) } // {}, $err );
}
# calls($wire, $graph) -> "kind name" of each Call in that graph
sub calls ($w, $g) {
    return map { ( $_->{fields}{dispatch_kind} // '' ) . ' ' . ( $_->{fields}{name} // '' ) }
        grep { $_->{op} eq 'Call' } ( $w->{methods}{$g}{nodes} // [] )->@*;
}

my $P = q{use v5.42; use experimental 'class';
class P {
  method run ($j) { return $self->go($j) }
  method go ($j) { return ($j, 2) }
}
};
{
    my ($w, $err) = wire( $P . q{my @r = P->new->run(1); print "@r\n";} );
    is [ calls($w, 'P::run') ], ['direct P::go'], 'a closed class: direct';
}
{
    my ($w) = wire( $P . q{class Q :isa(P) { method go ($j) { return 9 } } my @r = Q->new->run(1); print "@r\n";} );
    is [ calls($w, 'P::run') ], ['method go'], 'a subclass overrides: a method';
}
# (THE OWNER'S RULE: a class is closed unless an eval could name it. The evals of
# known code stand before `use v5.42`: under its %^H they are refused.)
{
    my ($w) = wire( q{eval "1"; } . $P . q{my @r = P->new->run(1); print "@r\n";} );
    is [ calls($w, 'P::run') ], ['direct P::go'], 'a string eval that cannot name the class: direct';
}
{
    my ($w) = wire( q{eval 'my $n = "P"; 1'; } . $P . q{my @r = P->new->run(1); print "@r\n";} );
    is [ calls($w, 'P::run') ], ['method go'], 'a string eval that names the class: a method';
}
{
    my ($w) = wire( $P . q{my $c = "P"; eval "class Q :isa($c) { }"; my @r = P->new->run(1); print "@r\n";} );
    is [ calls($w, 'P::run') ], ['method go'], 'a string eval made at run time: a method';
}
# THE EXITS MERGE: a list beside the call's own count (Chalk::CodeGen::Pipeline::_run)
{
    my ($w, $err) = wire( q{use v5.42; use experimental 'class';
class P {
  method run ($j) { try { die "x" if $j } catch ($e) { return ([], $e) } return $self->go($j) }
  method go ($j) { return ([1], undef) }
}
my @r = P->new->run(0); print scalar(@r), "\n";} );
    unlike $err, qr/exits merge a call of an unknown callee/, 'exits merging a list with the call: not refused';
}

done_testing;
