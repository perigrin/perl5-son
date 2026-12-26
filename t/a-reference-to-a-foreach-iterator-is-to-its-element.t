# ABOUTME: A reference to a foreach's `my` iterator -- taken in the body, or by a call it is passed to --
# ABOUTME: is a reference to the element perl aliases: a store through it is the array's, in the pass or after.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;

sub slurp ($f) { open my $fh, '<', $f or die "$f: $!"; local $/; return scalar <$fh> }

sub file_of ($src) {
    my $f = "$dir/" . $n++ . '.pl';
    open my $fh, '>', $f or die $!;
    print $fh $src;
    close $fh;
    return $f;
}

sub run_perl ($src) { my $f = file_of($src); return scalar qx(timeout 10 $^X $f 2>/dev/null) }

sub source ($body) {
    return <<~"SRC";
        use v5.36;
        sub h { \\\$_[0] } sub keep { push our \@KEPT, \\\$_[0]; 0 }
        my \$g = \\&h;
        my \@k = (3, 1, 2); my \%h = (a => 5); my (\@o, \$last);
        $body
        print join(",", \@k, "|", map({ ref \$_ ? \$\$_ : \$_ } \@o), "|", \%h), "\\n";
        SRC
}

sub round_trips ( $name, $body ) {
    my $src  = source($body);
    my $want = run_perl($src);
    my $f    = file_of($src);
    my $j    = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    is slurp("$dir/err") =~ s/^\S+ syntax OK\n//mr, '', "$name: the producer says nothing";
    my $d   = SoN::Deparse->new;
    my $out = $j ? $d->render( Sereal::Decoder->new->decode($j) ) : undef;
    return fail("$name: renders: " . ( $d->gap // 'no wire' )) unless defined $out;
    is run_perl($out), $want, $name or diag $out;
}

# BY A CALL IT IS PASSED TO

round_trips( 'a call over an array',   'for my $c (@k) { my $r = $g->($c); $$r++; push @o, $r } ${$o[0]} = 70;' );
round_trips( 'a call over a reverse',  'for my $c (reverse @k) { my $r = $g->($c); $$r++; push @o, $r } ${$o[0]} = 70;' );
round_trips( 'a call over a sort',     'for my $c (sort @k) { my $r = $g->($c); $$r++; push @o, $r } ${$o[0]} = 70;' );
round_trips( 'a call over a sort of keys', 'for my $c (sort keys %h) { my $r = $g->($c); $$r .= "x"; push @o, $r }' );
round_trips( 'a call that keeps it, over a reverse', 'for my $c (reverse @k) { my $r = keep($c); push @o, $r } $_-- for @k; push @o, map { $$_ } @main::KEPT;' );
round_trips( 'left early, over a reverse', 'sub f ($q, @p) { for my $c (reverse @p) { my $r = $q->($c); return $$r if $$r < 3 } return } push @o, f($g, @k);' );
round_trips( 'the block shape of chalk _last_token', <<'P' );
use feature 'current_sub';
my $walk = sub ($n, $inner) { return $n unless ref $n; my @kids = $n->@*;
    for my $c (reverse @kids) { my $r = __SUB__->($c, $inner); return $r if defined $r } return undef };
push @o, $walk->([1, [2, [7, undef]], undef, []], 0);
P

# BY THE BODY
round_trips( 'the body, over an array',   'for my $c (@k) { my $r = \$c; $$r *= 2; push @o, $r } ${$o[1]} = 70;' );
round_trips( 'the body, over a reverse',  'for my $c (reverse @k) { my $r = \$c; $$r *= 2; push @o, $r } ${$o[1]} = 70;' );
round_trips( 'the body, left early',      'for my $c (@k) { my $r = \$c; $$r .= "x"; last if $$r eq "1x" }' );

done_testing;
