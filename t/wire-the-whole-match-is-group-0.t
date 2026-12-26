# ABOUTME: `$&` is group 0 of the last match, as in perl (RX_BUFF_IDX_FULLMATCH is 0); and a capture
# ABOUTME: read after a match that only some paths made is perl's variable, tied to no one match.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# reads($src) -> what sub f's `$1` and `$&` reads are: "n:pattern" of a match, or the variable.
sub reads ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh "sub f (\$s, \$c) { $src } f('a', 1);\n"; close $fh;
    my $wire = qx($^X -Ilib -Mfeature=signatures -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $w = eval { Sereal::Decoder->new->decode($wire) } or return do { open my $e, '<', "$dir/err"; join '', <$e> };
    my @n  = $w->{methods}{'main::f'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    my %r;
    for (@n) {
        $r{"$_->{fields}{n}:" . ( $by{ $_->{inputs}[0] }{fields}{pattern} // '?' ) } = 1 if $_->{op} eq 'RegexCapture';
        $r{ '$' . $_->{fields}{symbol} } = 1 if $_->{op} eq 'EntryDef' && ( $_->{fields}{symbol} // '' ) =~ /\A(?:&|\d+)\z/;
    }
    return join ' ', sort keys %r;
}

for my $c (
    [ '$s =~ /b+/; return $&',                                  '0:b+' ],
    [ '$s =~ /(b)c/; return "$&$1"',                            '0:(b)c 1:(b)c' ],
    [ 'if ($s =~ /b+/) { return length $& } return 0',          '0:b+' ],
    [ '(my $t = $s) =~ s/b+/<$&>/; return $t',                  '0:b+' ],
    [ 'return $&',                                              '$&' ],
    [ 'if ($c && $s =~ /b+/) { return length $& } return 0',    '0:b+' ],
    [ 'if ($c && $s =~ /(b)+/) { return "$&$1" } return 0',     '0:(b)+ 1:(b)+' ],
    # (its left side made by a call: a branch, the groups carried out of its arm)
    [ 'my $x = ""; if ($c && ($x = join "", $s->@*) =~ /b+/) { return length $& } return 0',  '0:b+' ],
    [ 'my $x = ""; if ($c && ($x = join "", $s->@*) =~ /(b)+/) { return "$&$1" } return 0', '0:(b)+ 1:(b)+' ],
    [ 'if ($c && (join "", $s->{c}->@[$s->{i} .. $s->{c}->$#*]) =~ /b+/) { $s->{i} += length $& } return 0', '0:b+' ],
    [ 'my ($m, $x) = (0); if ($c eq "+") { $m = 1 } elsif ($c eq "{" && (join "", $s->{c}->@[ $s->{i} .. $s->{c}->$#* ]) =~ /b+/) { $m = 2; $s->{i} += length $& } return $m', '0:b+' ],
    # A MATCH ONLY SOME PATHS MADE
    [ '$s =~ /(x)/; $c && $s =~ /b/; return $1',                '$1' ],
    [ '$s =~ /(x)/; $c && $s =~ /b/; return $&',                '$&' ],
    [ '$s =~ /(x)/; $c or $s =~ /(b)/; return $1',              '$1' ],
    [ '$s =~ /(x)/; my $r = $c ? $s =~ /(a)/ : 0; return $1',   '$1' ],
    [ '$s =~ /(x)/; $c ? $s =~ /(a)/ : $s =~ /(b)/; return $1', '$1' ],
    # (the arms of one choice never both run, whichever B::SoN walks first)
    [ 'if ($s =~ /(a)/) { return $1 } elsif ($s =~ /(b)/) { return $1 } elsif ($s =~ /(d)/) { return $1 } 0', '1:(a) 1:(b) 1:(d)' ],
    [ 'my $x = 0; if ($s =~ /(a)/) { $x = $1 } elsif ($s =~ /(b)/) { $x = $1 } elsif ($c && $s =~ /(d)/) { $x = $1 } $x', '1:(a) 1:(b) 1:(d)' ],
    [ 'my $x = $s =~ /(a)/ ? $1 : $s =~ /(b)/ ? $1 : 0; $x',     '1:(a) 1:(b)' ],
    # (one every path makes after it is the last; a block's own is undone; an arm reads its own)
    [ '$c && $s =~ /b/; $s =~ /(x)/; return $1',                '1:(x)' ],
    [ '$s =~ /(x)/; if ($c) { $s =~ /(b)/; $c++ } return $1',   '1:(x)' ],
    [ '$s =~ /(x)/; $c ? ($s =~ /(a)/ and return $1) : 0; 1',   '1:(a)' ],
    [ '$c && $s =~ /b/; (my $t = $s) =~ s/(z)/$1$1/; return $t', '1:(z)' ],
) {
    is reads( $c->[0] ), $c->[1], $c->[0];
}

done_testing;
