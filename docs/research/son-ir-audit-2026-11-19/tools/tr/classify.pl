# usage: classify.pl  -> logs/_classes.tsv (name TAB class); prints counts and any unclassified
use v5.42.0;
my @rules = (   # [class, sub(name, program, why)]
  # --- wrong kind of value dereferenced
  [ R2  => sub ($n, $p, $w) { $n =~ /^tri/ && $w =~ /got=\[died/ } ],
  [ R2  => sub ($n, $p, $w) { $n =~ /^tri/ && $p =~ /my \$n = undef/ && $w =~ /want=\[v SCALAR/ } ],
  [ R21 => sub ($n, $p, $w) { $p =~ /local \$[hax]\[?\{?[a5k]\}?\]?;/ } ],
  [ R1  => sub ($n, $p, $w) { $n =~ /^tri/ || $p =~ /sprintf "%s", [%\@]\$n/ } ],
  # --- read-only
  [ R3  => sub ($n, $p, $w) { $w =~ /want=\[(?:\[[1u]\])?\] \(exit status 0, perl's 65280\)/ && $p !~ /use strict; (?:sub f|my \$n)/ } ],
  # --- sub tails and context
  [ R9  => sub ($n, $p, $w) { $p =~ /do \{ (?:1; )?\(.*?\) \}|sub r \{ \{ \(1, three\(\)\) \} \}/ && $p =~ /sub r|my \$f = sub/ } ],
  [ R12 => sub ($n, $p, $w) { $p =~ /sort(?: \{[^}]*\})? ?\(?(?:l\(\)|&l|P->l|\$f->\(\))|reverse (?:sort \{[^}]*\} )?l\(\)/ } ],
  [ R13 => sub ($n, $p, $w) { $p =~ /=~ \/\(\\?[ad]\)\/[,)]|=~ \/\(a\)\/, c\(\)|"3abc" =~/ } ],
  [ R10 => sub ($n, $p, $w) { $p =~ /return \((?:c\(\)|0), (?:reverse|values|keys)|return \((?:keys %x|reverse\(\@x\)), |\(0, reverse \@x\) \}/ } ],
  [ R14 => sub ($n, $p, $w) { $p =~ /(?:; |\} |c1 \{ )(?:return )?(?:my \$v = e[02]\(\);?|my \$v; \$v = e0\(\)|our \$g = e0\(\)|my \$v = e0\(\); \$v|scalar\(e[02]\(\)\)) \}/ } ],
  [ R15 => sub ($n, $p, $w) { $p =~ /(?:; |\} )(?:\{ ; \}|eval \{ die "x\\n" \}|if \(\$x\) \{ \}|unless \(\$x\) \{ \}) \}/ } ],
  [ R11 => sub ($n, $p, $w) { $p =~ /(?:; |\} )(?:return )?(?:keys %e[h]?|values %e[h]?|\(reverse e0\(\)\)|\$s =~ \/\(a\)\(b\)\/|localtime\(0\)|caller) \}/ } ],
  [ R16 => sub ($n, $p, $w) { $p =~ /\? "n" : \$f->\(\)|\? t\(\$x - 1\) : \(\)|\? \$t->\(\$x - 1\) : \(\)/ } ],
  # --- the operand rule's edges
  [ R6  => sub ($n, $p, $w) { $p =~ /printf\(?"%s-%s|die \$x(?:\[1\])?, c\(\)/ } ],
  [ R7  => sub ($n, $p, $w) { $p =~ /sub c \{ push \@\$?[ra], 9; "c" \}/ } ],
  [ R17 => sub ($n, $p, $w) { $p =~ /\(\) = \(\(\$x, undef, \$y\)|\(\) = \(\(undef, \$x\)/ } ],
  [ R18 => sub ($n, $p, $w) { $p =~ /my \$rf = \\\(/ } ],
  [ R8  => sub ($n, $p, $w) { $p =~ /\(\(\$x, \$y\) = \(\$y, \$x\), \$x\)|= split\(\/,\/, "7,8"\)\)|\(\(\$y, \$x\) = (?:two\(\)|"7,8" =~)|\(%h = \(k => 7\)\)/ } ],
  [ R19 => sub ($n, $p, $w) { $p =~ /\$x(?:\[\d\]|\{k\}|->\{k\}|->\[1\]|->\{a\}\{b\}|\[0\]\[0\])?--, (?:c\(\)|\$x)|for my \$e \(\$x--\)|\} \$x--\)|\+\+\$\$r, \+\+\$\$r/ } ],
  # --- aliases
  [ R5  => sub ($n, $p, $w) { $n =~ /^tr[fc]/ || $p =~ /for (?:my \$e )?\((?:\$c \? \@a : \(\)|\@a = \(7, 8\)|\(\@a, \@\$r\))\) \{ \$x = 6/ || ( $n =~ /^trs/ && $p =~ /^my [\$%]x = .*for my \$e \(/ ) } ],
  [ R4  => sub ($n, $p, $w) { $p =~ /\$a\[(?:\$#a|\@a - 1|scalar\(\@a\) - 1)|\@a\[[01] \.\. \$#a\]|(?:map|grep) \{ \$_(?:\+\+| \*= 2) \} %\$?h|\? \@a : \(\)|\(\(\$x \+= 1\) \*= 2\)/ } ],
  # --- single areas
  [ R20 => sub ($n, $p, $w) { $p =~ /sub \{ (?:1|"k"|\$_\[0\] \+ 1) \}/ } ],
  [ R22 => sub ($n, $p, $w) { $p =~ /chomp\(my \$e = \$[\@g]\)/ } ],
  [ R23 => sub ($n, $p, $w) { $p =~ /caller\(\) \}/ } ],
  [ R24 => sub ($n, $p, $w) { $p =~ /%-?0\d+s/ } ],
  [ R25 => sub ($n, $p, $w) { $p =~ /use overload '(?:\+|"")' => "/ } ],
  [ R26 => sub ($n, $p, $w) { $p =~ /\btie my/ } ],
  [ R27 => sub ($n, $p, $w) { $p =~ /defined &|->can\("NAME"\)/ } ],
  [ R28 => sub ($n, $p, $w) { $p =~ /my \@c = \@_; \@_ = / } ],
);
open my $in, '<', 'logs/_run1.log' or die;
open my $out, '>', 'logs/_classes.tsv' or die;
my ( %n, @un, %ex );
while (<$in>) {
    my ( $name, $v, $why ) = /^(\S+)\s+(\S+)\s*(.*)/ or next;
    next unless $v eq 'WRONG';
    my $p = do { local ( @ARGV, $/ ) = "p/$name.pl"; <> };
    chomp $p;
    my $c;
    for my $r (@rules) { if ( $r->[1]->( $name, $p, $why ) ) { $c = $r->[0]; last } }
    unless ($c) { push @un, "$name | $p | $why"; next }
    print $out "$name\t$c\n";
    $n{$c}++;
    push $ex{$c}->@*, $name;
}
say "$_ $n{$_}  (", join( ' ', grep { defined } $ex{$_}->@[ 0 .. 5 ] ), ")" for sort { ( $a =~ /(\d+)/ )[0] <=> ( $b =~ /(\d+)/ )[0] } keys %n;
my $t = 0; $t += $_ for values %n;
say "classified $t; unclassified ", scalar(@un);
say substr( $_, 0, 300 ) for @un;
