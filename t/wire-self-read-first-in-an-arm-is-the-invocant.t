# ABOUTME: `$self` is set as a method starts. Read first on the right of `||`, or in an arm, it is no `my` of
# ABOUTME: that arm: after the join it is the invocant on both ways, and never undef.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir  = tempdir( CLEANUP => 1 );
my %body = (
    'on the right of ||'       => 'return $self->w($n) if !$n || $self->l($n); return 7',
    'on the right of &&'       => 'my $r = $n && $self->l($n); return $self->w( $r ? 1 : 2 )',
    'in an arm of ?:'          => 'my $z = $n ? $self->w(1) : 5; return $self->w($z)',
    'in an if'                 => 'if ($n) { $self->w(1) } return $self->w($n)',
    'in a loop'                => 'for my $j ( 1 .. $n ) { $self->w($j) } return $self->w($n)',
    'in an eval'               => 'eval { $self->w(1); 1 }; return $self->w($n)',
    'in an assignment with //' => '$n //= $self->w(3); return $self->w($n)',
);
for my $where ( sort keys %body ) {
    my $file = "$dir/p.pl";
    open my $out, '>', $file or die $!;
    print $out "use v5.42; use feature 'class'; no warnings; class F { method w (\$n) { return \$n + 1 } method l (\$n) { return \$n == 5 } method c (\$n) { $body{$where} } } say F->new->c(\$_) for 0, 5, 6;";
    close $out;
    my $wire = eval { Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $file 2>/dev/null) ) };
    my $nodes = $wire && $wire->{methods}{'F::c'} && $wire->{methods}{'F::c'}{nodes};
    if ( !$nodes ) { fail "$where: translates"; next }
    my %op = map { ( $_->{id} => $_ ) } @$nodes;
    my @calls = grep { $_->{op} eq 'Call' } @$nodes;
    is [ map { my $of = $op{ $_->{inputs}[0] }; $of->{op} . ' ' . ( $of->{fields}{symbol} // '' ) } @calls ],
        [ ('LexicalAccess self') x @calls ], "$where: each call is of \$self";
}

done_testing;
