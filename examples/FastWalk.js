/*: @plugindesc Example add-on: move one speed step faster.
 *  @target MZ
 */
(function() {
  var original = Game_CharacterBase.prototype.realMoveSpeed;
  Game_CharacterBase.prototype.realMoveSpeed = function() {
    return original.call(this) + (this === $gamePlayer ? 1 : 0);
  };
})();
