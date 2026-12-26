# ABOUTME: A lifted body B::SoN refuses (an anon sub, a comparator, a map block's sub) refuses the
# ABOUTME: whole program, naming the cause: no wire is written that calls into nothing.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);


my $dir = tempdir(CLEANUP => 1);


sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

# The body is refused for $cause, and the program with it. Before, the wire
# was written without the body, and what the deparser made of it died
# "Undefined subroutine" -- a render that looked successful.
sub caller_refuses ($src, $cause, $name) {
    is graph_of($src), undef, "$name: no wire";
    like producer_stderr(), $cause, "$name: the body is refused, naming its cause";
}

my $ctx  = qr/GAP: a \/g match in the caller's context/;
my $last = qr/GAP: a store to an array's last index/;


caller_refuses(q{my $f = sub { my $s = shift; $s =~ /\d/g }; my $x = $f->("a1"); print "$x\n";},
    $ctx, 'an anon sub held in a lexical');
caller_refuses(q{my $x = sub { my $s = shift; $s =~ /\d/g }->("a1"); print "$x\n";},
    $ctx, 'an anon sub called where it is written');
caller_refuses(q{my $f = sub { my $g = sub { my $s = shift; $s =~ /\d/g }; $g->(shift) }; my $x = $f->("a1"); print "$x\n";},
    $ctx, 'an anon sub nested in an anon sub');
caller_refuses(q{my @r = sort { my $f = sub { $_[0] =~ /\d/g }; $f->("a$a") <=> 0 or $a <=> $b } 3,1,2; print "@r\n";},
    $ctx, 'an anon sub in a sort comparator block');
caller_refuses(q{my @r = map { my $f = sub { $_[0] =~ /\d/g }; scalar $f->($_) } "a1","b"; print "@r\n";},
    $ctx, 'an anon sub in a map block');
caller_refuses(q{sub g { my $s = shift; $s =~ /\d/g } my $x = g("a1"); print "$x\n";},
    $ctx, 'a named sub');
caller_refuses(q{sub byg { "$a" =~ /3/g } my @r = sort byg 3,1,2; print "@r\n";},
    $ctx, 'a named sort comparator');

# ANY REFUSAL, not only the /g one: an anon body refused for an unrelated
# cause left the same dangling call.
caller_refuses(q{my $f = sub { my @a = (1,2); $#a++; scalar @a }; print $f->(), "\n";},
    $last, 'an anon sub refused for another cause');
caller_refuses(q{my %h = (k => sub { my @a = (1,2); $#a++; scalar @a }); print $h{k}->(), "\n";},
    $last, 'an anon sub stored in a hash');

caller_refuses(q{package P; sub m1 { my ($c, $s) = @_; $s =~ /\d/g } package main; my $x = P->m1("a1"); print "$x\n";},
    $ctx, 'a method');

done_testing;
