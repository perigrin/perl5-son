# ABOUTME: What a question of the whole program costs does not grow with its files: whether any sub
# ABOUTME: deletes is asked of each sub once, and a phase block is asked only about its own file.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();

my $dir = File::Temp->newdir;
sub put ( $name, $text ) { open my $h, '>', "$dir/$name" or die $!; print $h $text; close $h }

put( 'AskCount.pm', <<'PERL' );
package AskCount;
use v5.42.0;
use B::SoN ();
use SoN::FromOptree ();
no warnings 'redefine';
no strict 'refs';
my ( %deletes, %phase );
my $under = \&SoN::FromOptree::_subtree_ops;
*SoN::FromOptree::_subtree_ops = sub {
    my $i = 0;
    while ( my $by = ( caller ++$i )[3] ) { $deletes{ ${ $_[0] } }++, last if $by eq 'SoN::FromOptree::_body_may_delete' }
    return $under->(@_);
};
my $slots = \&SoN::FromOptree::_outer_main_slots;
*SoN::FromOptree::_outer_main_slots = sub {
    my $gv = $_[0]->GV;
    $phase{ ${ $_[0] } }{ ${ $_[1] // SoN::FromOptree::_main_cv() } }++ if $gv->can('NAME') && $gv->NAME eq 'BEGIN';
    return $slots->(@_);
};
my $all = \&B::SoN::_translate_program;
*B::SoN::_translate_program = sub {
    my @r = $all->(@_);
    my ($most) = sort { $b <=> $a } values %deletes;
    print STDERR 'ASKED ', scalar( keys %deletes ), ' MOST ', $most // 0, "\n";
    print STDERR 'PHASE ', scalar( keys %phase ), ' FILES ', ( sort { $b <=> $a } map { scalar keys %$_ } values %phase )[0] // 0, "\n";
    @r;
};
1;
PERL

# (each file maps over a hash's values and calls a sub from there)
my @files = qw(One Two Three);
put( "$_.pm", <<"PERL" ) for @files;
package $_;
use v5.36;
my \$seen;
BEGIN { \$seen = 1 }
my %h = ( a => 1 );
sub twice (\$n) { return \$n * 2 }
sub all { return map { twice(\$_) } values %h }
my \@at_start = map { twice(\$_) } values %h;
sub first { return \$at_start[0] + \$seen }
1;
PERL
put( 'p.pl', "use v5.36;\nuse lib '$dir';\n" . join( '', map { "use $_;\n" } @files ) . 'print join( " ", ' . join( ', ', map { "$_\::all(), $_\::first()" } @files ) . " ), \"\\n\";\n" );

my $err = qx($^X @{[ map { "-I$_" } @INC ]} -I$dir -MAskCount -MO=-q,SoN,sereal $dir/p.pl 2>&1 >$dir/out);
my ( $asked, $most ) = $err =~ /ASKED (\d+) MOST (\d+)/;
cmp_ok $asked // 0, '>', 5, 'whether a sub deletes was asked of the subs' or diag $err;
# (a sub's own map body has roots of its own: only the program's scan reads a whole sub)
is $most, 1, 'of each once, whatever the number of files' or diag $err;
my ( $blocks, $of ) = $err =~ /PHASE (\d+) FILES (\d+)/;
cmp_ok $blocks // 0, '>', 2, 'the BEGIN blocks were asked what they close over' or diag $err;
is $of, 1, 'each about the file it is in' or diag $err;

done_testing;
