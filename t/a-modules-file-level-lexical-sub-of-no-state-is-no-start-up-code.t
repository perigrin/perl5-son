# ABOUTME: A followed module's file-level `my sub` that closes over nothing but other such subs is a fixed
# ABOUTME: binding, not start-up code; a file lexical it shares is read through the clone a method holds.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub run_err ($mod, $prog) {
    $n++;
    mkdir "$dir/m$n";
    open my $m, '>', "$dir/m$n/LexSubMod.pm" or die $!;
    print $m $mod;
    close $m;
    open my $p, '>', "$dir/p$n.pl" or die $!;
    print $p $prog;
    close $p;
    qx($^X -Ilib -I$dir/m$n -MO=-q,SoN,sereal $dir/p$n.pl 2>$dir/p$n.err >$dir/p$n.json);
    open my $j, "<", "$dir/p$n.json" or die $!;
    my $w = eval { Sereal::Decoder->new->decode( join "", <$j> ) } // {};
    open my $e, "<", "$dir/p$n.err" or die $!;
    return ( $w->{start_up} // "" ) . join( "", <$e> );
}
my $gap  = qr/GAP: a followed module's file-level code beyond plain `our` data \(LexSubMod: clonecv\)/;
my $prog = "use v5.42; use lib '.'; use LexSubMod; print LexSubMod->new->m(21), qq{\\n};\n";
# (FOUND SELF-HOSTING: chalk's WireReads.pm, `class ... { my sub _f($n) {...} ... }`)
my $pure = <<'EOF';
use v5.42; use experimental 'class';
class LexSubMod {
    my sub twice($x) { return $x * 2 }
    my sub also($x) { return twice($x) }
    method m($y) { return also($y) }
}
1;
EOF
my $state = <<'EOF';
use v5.42; use experimental 'class';
class LexSubMod {
    my $count = 0;
    my sub bump($x) { $count++; return $x * 2 }
    method m($y) { return bump($y) }
}
1;
EOF
unlike run_err( $pure, $prog ), $gap, 'lexical subs closing over only lexical subs: no start-up code';
# (one reading a file hash -- WireReads.pm's on_chain, %ORDERED_READ: its
# value at CHECK is in the clone the method holds, not the PROTOCV)
my $reads = <<'EOF';
use v5.42; use experimental 'class';
class LexSubMod {
    my %K = map { ( $_ => 1 ) } qw(a b);
    my sub look($x) { return $x * 2 + ( $K{a} // 0 ) }
    method m($y) { return look($y) }
}
1;
EOF
unlike run_err( $reads, $prog ), qr/GAP/, 'a lexical sub reading a file hash: its value seen, no refusal';
unlike run_err( $state, $prog ), qr/GAP/, 'one storing a file lexical: translates (chalk: t2-a-modules-lexical-sub-shares-its-file-lexicals.t)';
done_testing;
