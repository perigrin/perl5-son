# ABOUTME: A module the compiler loaded before B::SoN (here by -M) is compiled again with
# ABOUTME: perl's peephole off, as the program is: its subs translate, none underflow.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);
{
    open my $o, '>', "$dir/Early.pm" or die $!;
    print $o "package Early;\nsub first_of { return \$_[0] }\nsub key { my \$h = shift; return \$h->{list}[0] }\n1;\n";
    close $o;
}

sub wire ($src) {
    my $f = "$dir/w." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -I$dir -MEarly -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!; local $/; my $err = <$e>;
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), $err );
}

my ( $d, $err ) = wire(q{use Early; print Early::key({ list => [ Early::first_of(4) ] }), "\n";});
ok $d, 'translates' or diag $err;
unlike $err, qr/INTERNAL ERROR/, 'no internal error in a sub of the module';
# aelemfast and multideref, the peephole's fused element reads, are what the
# two subs held: compiled again they are aelem and helem, and translate.
ok exists $d->{methods}{"Early::$_"}, "Early::$_ translates" for qw(first_of key);

done_testing;
