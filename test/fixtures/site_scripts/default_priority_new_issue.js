$(function() {
  if (!$('form').hasClass('new_issue')) {
    // Do not process on edit
    return;
  }

  // Estimated time, Assignee, and Priority
  switch($('#issue_tracker_id').val()) {

    case '6':
    case '10':
      $('#issue_priority_id').val('12'); // Set priority when tracker ID is 6 or 10
      break;
  }
});
