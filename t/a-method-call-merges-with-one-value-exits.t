# ABOUTME: A sub whose exits merge a method or code-value call (its count unknown) with exits of
# ABOUTME: one value each lowers; merged with a list, an empty return or an array too, made in its caller's context.
use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);
use SoN::Deparse;

# FOUND COMPILING CHALK'S t/**: File::Temp::_wrap_file_spec_tmpdir is
# `return File::Spec->tmpdir unless ...; ... return $tmpdir; ...`. Every exit
# merged with an unknown-count call was refused (audit 7, V4), and 5 of the
# sampled tests with it. Through chalk, a merge of such a call with exits of
# one value each prints what perl prints in list, scalar and count context;
# with `()`, a bare return, an array or a ?: with a list arm the call was
# taken as one element (`1 [b]` for `2 [a b]`): the call did not say its
# context. It does now (`want: caller`), and nothing is refused here.

my $dir = tempdir( CLEANUP => 1 );
sub run_perl ($src) {
    my $f = "$dir/r" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null);
}
sub produce ($src) {
    my $f = "$dir/g" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $f 2>$dir/err);
    my $err  = do { open my $e, '<', "$dir/err" or die; local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
    return ( $json, $err );
}

my $src = <<'P';
package K; sub p { ("a","b") } sub q { () } sub r { "z" }
package main;
our $g = "G";
sub f { my ($c, $m, $w, $v) = @_; return $v if $w == 1; return $g if $w == 2; return "k" if $w == 3; $c->$m }
sub show { my ($n, $t, @b) = @_; print "$n: ", scalar(@b), " [@b] ", defined $t ? $t : "undef", "\n" }
for my $m (qw(p q r)) { for my $w (0 .. 3) { show("$m$w", scalar(f("K", $m, $w, "v")), f("K", $m, $w, "v")) } }
P

my ( $json, $err ) = produce($src);
is $err, '', 'exits of one value each merged with an unknown-count call: nothing refused';
my $out = SoN::Deparse->new->render( eval { JSON::PP->new->decode($json) } // {} );
ok defined $out, 'it renders' or done_testing, exit;
is run_perl($out), run_perl($src), 'and prints what perl prints, every context';

# THE CALL IN A ?: ARM: the producer lowers it (chalk keeps its count), but
# the deparser bound it to a `$eff`, one element for q's () -- it refuses.
( $json, $err ) = produce(<<'P');
package K; sub p { ("a","b") } sub q { () }
package main;
sub h { my ($c, $w) = @_; return $c->p unless $w; my $x = "x$w"; return $w > 5 ? $x : $c->q }
my @b = h("K", 1); print scalar(@b), "\n";
P
is $err, '', 'a ?: arm holding the call is lowered too';
my $d = SoN::Deparse->new;
is scalar( eval { $d->render( JSON::PP->new->decode($json) ) } ), undef, 'and the deparser refuses it';
like $d->gap // $@, qr/a call of an unknown callee made in the caller's context, read other than by the exit/, '... by name';

# A SUB'S CALL beside it: its graph gives its count (File::Temp's croak).
( undef, $err ) = produce( "package K; sub p { ('a','b') } package main; sub k { () }\nsub f { return k() if \$_[1]; \$_[0]->p }\nmy \@x = f('K', 0); print \"\@x\\n\";\n" );
is $err, '', '`return k()` beside the call is lowered';

for my $ret ( 'return if $_[1]', 'return @A if $_[1]', 'return ("t","u") if $_[1]', 'return $_[2] ? "a" : ("b","c") if $_[1]' ) {
    my ( $j, $e ) = produce( "package K; sub p { ('a','b') } package main; our \@A = (1,2);\nsub f { $ret; \$_[0]->p }\nmy \@x = f('K', 0); print \"\@x\\n\";\n" );
    is $e, '', "`$ret` beside the call is built";
    is [ map { $_->{fields}{want} } grep { $_->{op} eq 'Call' } ( JSON::PP->new->decode($j)->{methods}{'main::f'} // {} )->{nodes}->@* ], ['caller'],
        '... the call made in the caller\'s context';
}

done_testing;
