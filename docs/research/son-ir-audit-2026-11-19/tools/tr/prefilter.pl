# usage: prefilter.pl GROUP OUTDIR < programs (one per line)
# Keeps a program perl compiles, that ends by itself, prints no address, and
# gives one answer under three hash seeds. Writes OUTDIR/GROUPnn.pl; says why it drops.
use strict; use warnings;
my ($group, $out) = @ARGV;
my $tmp = "$out/_pre_$group.pl";
my (@keep, %drop, %seen);
while (my $p = <STDIN>) {
    chomp $p; next unless $p =~ /\S/; next if $p =~ /^#/;
    next if $seen{$p}++;
    $p =~ s/\\n\\n/\n/g if $p =~ /^format|\bformat [A-Z_]+ =/;   # formats need real lines: write "\n\n" for a newline
    open my $o, '>', $tmp or die; print $o $p, "\n"; close $o;
    my $c = qx(perl -c $tmp 2>&1);
    if ($? != 0) { $drop{nocompile}++; print STDERR "NOCOMPILE $p\n   $c" if $ENV{V}; next }
    my (%outs, $bad);
    for my $seed (1, 2, 3, 7, 11, 42) {
        my $o = qx(PERL_HASH_SEED=$seed PERL_PERTURB_KEYS=1 timeout 10 perl $tmp 2>$tmp.err </dev/null);
        my $st = $?;
        my $e = do { local (@ARGV, $/) = "$tmp.err"; <> } // '';
        if (($st & 127) || ($st >> 8) == 124 || (($st >> 8) >= 129 && ($st >> 8) <= 160)) { $bad = 'signal_or_timeout'; last }
        if ($e =~ /Attempt to free|semi-panic|panic:|freed/) { $bad = 'freed'; last }
        if ($o =~ /0x[0-9a-f]{4,}|\((?:0x)?[0-9a-f]{8,}\)/) { $bad = 'address'; last }
        $outs{"$st\0$o"}++;
    }
    if ($bad) { $drop{$bad}++; print STDERR "DROP $bad: $p\n"; next }
    if (keys %outs > 1) { $drop{seed}++; print STDERR "DROP seed: $p\n"; next }
    push @keep, $p;
}
unlink $tmp, "$tmp.err";
my $w = @keep > 999 ? 4 : @keep > 99 ? 3 : 2;
my $i = 0;
for my $p (@keep) {
    my $f = sprintf "%s/%s%0${w}d.pl", $out, $group, ++$i;
    open my $o, '>', $f or die; print $o $p, "\n"; close $o;
}
print "$group kept ", scalar(@keep), " dropped ", join(' ', map { "$_=$drop{$_}" } sort keys %drop), "\n";
