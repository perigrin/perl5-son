# ABOUTME: `$h{k} // "u"` in a list, and a later operand that takes the element out (delete, shift, pop) and hands it
# ABOUTME: on: perl's list holds the same scalar, its value as it was. A store after it, or a value freed, is refused.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub gap ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err";
    my $err = do { local $/; <$e> } // '';
    return length $wire ? '' : $err =~ /GAP: (.{20})/ ? $1 : "no wire: $err";
}
is gap($_), '', $_ for (
    'my %h = (k => 1); print sprintf("%s|%s", $h{k} // "u", (delete $h{k}));',
    'my %h = (k => 1); print join("|", $h{k} // "u", (delete $h{k}));',
    'my %h = (k => 1); my $d; print join("|", $h{k} // "u", ($d = delete $h{k}));',
    'my @a = (1, 2, 3); print join("|", $a[0] || "u", shift(@a));',
    'my @a = (1, 2, 3); print join("|", $a[2] && $a[2], pop(@a));',
);
is gap($_), 'an SV operand handed', $_ for (
    'my %h = (k => 1); print join("|", $h{k} // "u", (delete $h{k}), $h{k} = 5);',
    'my %h = (k => 1); print join("|", $h{k} // "u", do { delete $h{k}; 1 });',
);
done_testing;
