# ABOUTME: Every class of node with its fields, read from the source, and random arguments for making
# ABOUTME: one: shared by the scripts whose answers from C and from Perl are compared.
use v5.42.0;
use utf8;
no warnings;
use SoN::IR::NodeFactory ();

our $LIB = $INC{'SoN/IR/Node.pm'} =~ s{/Node\.pm\z}{}r;

# WHAT EACH CLASS HAS, read from its source: a field added there is asked about here.
our ( %fields, %parent, %methods );
for my $file ( "$LIB/Node.pm", "$LIB/Value.pm", glob "$LIB/Node/*.pm" ) {
    open my $fh, '<:utf8', $file or die "$file: $!";
    my $class;
    while (<$fh>) {
        if (/^class (SoN::\S+)(?:\s+:isa\((\S+)\))?/) { $class = $1; $parent{$class} = $2; next }
        next unless $class;
        push $fields{$class}->@*, { name => $1, param => $2 && ( $4 // $1 ), reader => $5, required => $2 && !$6 }
            if /^\s*field \$(\w+)\s*(:param(\((\w+)\))?)?\s*(:reader)?\s*(=)?/;
        push $methods{$class}->@*, $1 if /^\s*method (\w+)/;
    }
}
my %IN_BASE = map { $_ => 1 } qw(SoN::IR::Node);
sub chain ($c) { my @c; while ($c) { unshift @c, $c; $c = $parent{$c} } return @c }
sub fields_of ($c) { return map { ( $fields{$_} // [] )->@* } grep { !$IN_BASE{$_} } chain($c) }

my @types = ( sort keys SoN::IR::Stamp::lattice_parents()->%* );
our @all = map { my $t = $_; ( $t, eval { SoN::IR::Stamp->new( type => "Maybe[$t]" ); 1 } ? "Maybe[$t]" : () ) } @types;
our @ops = map { s/.*:://r } grep { /::Node::/ } sort keys %parent;
my @VALUES = ( undef, 0, 1, '', 'abc', "\x{e9}t\x{e9}", "\x{263a}", -3, 2.5, '007', 'a|b' );
my %ARRAY = map { $_ => 1 } qw(code_bodies unless param_names captures predecessors);
my @MADE;
sub pick (@from) { return $from[ rand @from ] }
sub args_for ( $f, $op ) {
    my %a;
    my $n = int rand 4;
    $a{inputs} = [ map { rand() < 0.06 ? undef : rand() < 0.08 ? [ map { pick(@MADE) } 0 .. rand 3 ] : pick(@MADE) } 1 .. $n ] if rand() < 0.93;
    for my $fd ( fields_of("SoN::IR::Node::$op") ) {
        my $p = $fd->{param} or next;
        next unless $fd->{required} ? rand() < 0.98 : rand() < 0.4;
        $a{$p} = $p eq 'region' ? pick( grep { $_->operation =~ /\A(?:Region|Loop)\z/ } @MADE )
            : $ARRAY{$p}        ? [ map { pick(qw(x y z)) } 0 .. rand 3 ]
            : $p eq 'sigil'     ? pick(qw($ @ %))
            : $p eq 'left' || $p eq 'right' || $p eq 'operand' ? pick(@MADE)
            : $p eq 'symbol' || $p eq 'package' ? pick(qw(a b main ENV $ !))
            : $p eq 'targ'      ? int rand 9
            :                     pick( $fd->{required} ? @VALUES[ 1 .. $#VALUES ] : @VALUES );
    }
    $a{stamp}        = SoN::IR::Stamp->new( type => pick(@all) ) if rand() < 0.4;
    $a{mem}          = pick(@MADE) if rand() < 0.15 && @MADE;
    $a{compat_class} = 'Old' if rand() < 0.03;
    $a{nonsense}     = 1     if rand() < 0.01;
    return %a;
}

1;
