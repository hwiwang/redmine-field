$(function() {

  // In IE, option is not hidden by "display:none", so "disabled" it to make it unselectable.
  const hideOption = function(option) {
    option.hide();
    option.attr("selected", false);
    option.prop('disabled', true);
  }
  const showOption = function(option) {
    option.show();
    option.prop('disabled', false);
  }

  // If set "Insert Position" is "Bottom of issue form",
  // it will be executed every time the tracker is changed,
  // so there is no need to execute it on the onchange event.
  switch($('#issue_tracker_id').val()) {
    case '10':
      showOption($('#issue_priority_id > option[value="1"]'));
      showOption($('#issue_priority_id > option[value="2"]'));
      hideOption($('#issue_priority_id > option[value="16"]'));
      hideOption($('#issue_priority_id > option[value="11"]'));
      hideOption($('#issue_priority_id > option[value="10"]'));
      break;

    case '6':
      hideOption($('#issue_priority_id > option[value="11"]'));
      hideOption($('#issue_priority_id > option[value="10"]'));
      hideOption($('#issue_priority_id > option[value="16"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;

 case '4':
      hideOption($('#issue_priority_id > option[value="16"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;

 case '5':
      hideOption($('#issue_priority_id > option[value="11"]'));
      hideOption($('#issue_priority_id > option[value="10"]'));
      hideOption($('#issue_priority_id > option[value="16"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;

 case '8':
      hideOption($('#issue_priority_id > option[value="11"]'));
      hideOption($('#issue_priority_id > option[value="10"]'));
      hideOption($('#issue_priority_id > option[value="16"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;

 case '9':
      hideOption($('#issue_priority_id > option[value="11"]'));
      hideOption($('#issue_priority_id > option[value="10"]'));
      hideOption($('#issue_priority_id > option[value="16"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;


    case '7':
      hideOption($('#issue_priority_id > option[value="11"]'));
      hideOption($('#issue_priority_id > option[value="10"]'));
      hideOption($('#issue_priority_id > option[value="12"]'));
      hideOption($('#issue_priority_id > option[value="13"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;

    default:
      showOption($('#issue_priority_id > option[value="1"]'));
      showOption($('#issue_priority_id > option[value="2"]'));
      showOption($('#issue_priority_id > option[value="3"]'));
      showOption($('#issue_priority_id > option[value="4"]'));
      break;
  }

});
