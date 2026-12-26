# ABOUTME: A body lifted from a module's file (an anon sub, a sort block) is named by that module, not by the program:
# ABOUTME: one at the same place in two files is two bodies, and a sort block there reads its own file's lexicals.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();

my $dir = File::Temp->newdir;
sub file ($name, $src) { open my $h, '>', "$dir/$name" or die $!; print $h $src; close $h }
file("$_->[0].pm", "package $_->[0]; use v5.42; my \%w = (a => $_->[1]); my \$f = sub { $_->[1] }; my \@l = sort { (\$w{\$a} // 5) <=> (\$w{\$b} // 5) || \$a cmp \$b } qw(b a c); sub f { \$f->() } sub l { \"\@l\" } 1;\n")
    for [ UnA => 1 ], [ UnB => 9 ];
file('u.pl', "use v5.42; use UnA; use UnB; my \$f = sub { 0 }; print \$f->(), UnA::f(), UnB::f(), UnA::l(), UnB::l();\n");
my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -I$dir -MO=-q,SoN,sereal,not_package=SoN $dir/u.pl 2>$dir/err) );
my @bodies = sort grep { /__ANON__|__SORTCMP__/ } keys $w->{methods}->%*;
is [ map { s/:\d.*\z//r } @bodies ], [ 'UnA::__FILE__::__ANON__', 'UnA::__FILE__::__SORTCMP__', 'UnB::__FILE__::__ANON__',
    'UnB::__FILE__::__SORTCMP__', 'main::__PROGRAM__::__ANON__' ], 'each body once, by the file it is of';
for my $m (qw(UnA UnB)) {
    my ($cmp) = grep { /\A${m}::__FILE__::__SORTCMP__/ } @bodies;
    my ($pad) = grep { $_->{op} eq 'LexicalAccess' } ( $w->{methods}{ $cmp // '' }{nodes} // [] )->@*;
    like $pad->{fields}{file}, qr/$m\.pm\z/, "$m\'s sort block reads its own file's lexical";
}
done_testing;
