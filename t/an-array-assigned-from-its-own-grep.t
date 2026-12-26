# ABOUTME: `@a = grep { ... } @a` (a map too) copies what it keeps, so a reference to an old element holds
# ABOUTME: the old element (sort and a slice too); the array itself in the list, and an in-place reverse, still refuse.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run_perl ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>/dev/null); unlink $f; return $out;
}

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src);
    my $err  = producer_stderr();
    is $err, '', "$name: the producer says nothing";
    if (!$data) { fail "$name: translates"; return }
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) {
        my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s;
        fail "$name: renders"; diag $g; return;
    }
    my $got = run_perl($out);
    is $got, $want, $name
        or diag "--- emitted ---\n$out--- got ---\n$got--- want ---\n$want";
}

round_trips(<<'EOP', q{case 0});
my @a=(1,2,3); my $r=\$a[1]; @a = grep { $_ > 1 } @a; $$r = 9; print "@a $$r\n";

EOP
round_trips(<<'EOP', q{case 1});
my @a=(1,2,3); my $r=\$a[1]; @a = map { $_ + 1 } @a; $$r = 9; print "@a $$r\n";

EOP
round_trips(<<'EOP', q{case 2});
my @k; sub keep { push @k, \$_[0]; $_[0] > 1 } my @a=(1,2,3); @a = grep { keep($_) } @a; ${$k[1]} = 9; print "@a ${$k[1]}\n";

EOP
round_trips(<<'EOP', q{case 3});
my @k; sub keep { push @k, \$_[0]; } my @a=(1,2,3); keep(@a); @a = grep { $_ > 1 } @a; $a[0] = 7; print "@a ${$k[0]}\n";

EOP
round_trips(<<'EOP', q{case 4});
sub ok { $_[0] > 1 } sub all { scalar @_ } my %s; my @a=(1,2,3,2); my $n = all(@a); @a = grep { !$s{$_}++ } @a; @a = grep { ok($_) } @a; print "@a $n ", all(@a), "\n";

EOP
round_trips(<<'EOP', q{case 5});
my @a=(1,2,3); my $r=\$a[1]; for my $c (1,0) { @a = grep { $_ != 1 } @a if $c; $$r += 5; print "@a $$r\n" }

EOP
round_trips(<<'EOP', q{case 6});
my @a=(1,2,3); my $f = sub { join ",", @a }; my $r=\$a[1]; @a = grep { $_ > 1 } @a; $$r = 9; print "@a $$r ", $f->(), "\n";

EOP
round_trips(<<'EOP', q{case 7});
our @a=(1,2,3); my $r=\$a[1]; @a = grep { $_ > 1 } @a; $$r = 9; print "@a $$r\n";

EOP
round_trips(<<'EOP', q{case 8});
sub bump { $_[0]++ } my @a=(1,2,3); @a = grep { bump($_); $_ > 2 } @a; print "@a\n";

EOP
round_trips("my \@a=(3,1,2); my \$r=\\\$a[1]; \@a = $_; \$\$r = 9; print \"\@a \$\$r\n\";", $_)
    for 'sort @a', 'sort { $b <=> $a } @a', 'sort { $a <=> $b } grep { $_ > 1 } @a', '@a[1,2]', 'reverse sort @a';
graph_of('my @a=(3,1,2); my $r=\$a[1]; @a = (0, @a); $$r = 9; print "@a $$r\n";');
like producer_stderr(), qr/GAP: a `my` array assigned whole from itself/, 'the array itself in the list: refused';
graph_of('my @a=(3,1,2); my $r=\$a[1]; @a = reverse @a; $$r = 9; print "@a $$r\n";');
like producer_stderr(), qr/GAP: an in-place reverse of an array/, 'reversed in place: refused';

done_testing;
