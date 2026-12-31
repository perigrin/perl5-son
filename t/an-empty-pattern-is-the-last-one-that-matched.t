# ABOUTME: `$s =~ //` matches the last pattern that matched: a choice on whether each match before it did.
# ABOUTME: Where only the run can tell which that is, it is refused by name; `split //` is a real empty pattern.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();

my $dir = File::Temp->newdir;
my sub said ($text) {
    open my $h, '>', "$dir/p.pl" or die "$dir/p.pl: $!";
    say $h "use v5.42;\n$text";
    close $h;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>&1 >/dev/null);
    return $out =~ /(GAP:[^\n]*)/ ? $1 : '';
}

for my $built (
    'my $s = "b"; say 1 if $s =~ //;',
    'my $s = "b"; my $ok = $s =~ /(x)|b/; my ($got) = $s =~ //;',
    'my $s = "b"; if ( $s =~ /(b)/ ) { $s =~ //; say $1 }',
    'sub f ($s) { return $s =~ /b/ && $s =~ // } f("b");',
    'for my $s (qw(a b)) { say $s if $s =~ // }',
    'my $s = "b"; $s =~ /b/; $s =~ //; say 1 if $s =~ //;',
    'my $s = "b"; { $s =~ /b/ } say 1 if $s =~ //;',
    'sub f ($s) { return split //, $s } f("ab");',
) {
    is said($built), '', $built;
}

for my $case (
    [ q{the caller's},                   'sub f ($s) { return $s =~ // ? 1 : 0 } f("b");' ],
    [ 'one of an earlier pass',          'for my $s (qw(a b)) { say $s if $s =~ //; $s =~ /b/ }' ],
    [ 'a s///, or a pattern made at',    'my $s = "b"; $s =~ s/b/c/; say 1 if $s =~ //;' ],
    [ 'one that may not have run',       'my $s = "b"; my $x = @ARGV && $s =~ /b/; say 1 if $s =~ //;' ],
    [ 'matched with /g',                 'my $s = "b"; $s =~ /b/; my @l = $s =~ //g;' ],
    [ 'whose pattern is one of several', 'my $s = "b"; $s =~ /(b)/; $s =~ //; say $1;' ],
) {
    my ( $why, $text ) = $case->@*;
    like said($text), qr/GAP: .*\Q$why\E/, "refused: $text";
}

done_testing;
